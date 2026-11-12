import AVFAudio
import Foundation

@MainActor
final class PlaybackGraph {

  let engine: AVAudioEngine
  private let endPlayer = AVAudioPlayerNode()
  private let endFormat = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
  private let players: [ClipPlayer]
  private let duration: TimeInterval

  init(document: AudioTimeline.Document, engine: AVAudioEngine = .init()) throws {
    self.engine = engine
    let duration = document.duration
    self.duration = duration
    guard duration.isFinite, duration >= 0,
      duration / 0.25 * endFormat.sampleRate < Double(Int64.max)
    else {
      throw AudioTimeline.Failure.invalidDocument
    }
    players = try document.tracks.flatMap { track in
      try track.clips.map { clip in
        try ClipPlayer(clip: clip, track: track, duration: duration)
      }
    }
    for player in players {
      engine.attach(player.node)
      engine.attach(player.pitch)
      engine.connect(player.node, to: player.pitch, format: player.file.processingFormat)
      engine.connect(player.pitch, to: engine.mainMixerNode, format: player.file.processingFormat)
    }
    engine.attach(endPlayer)
    engine.connect(endPlayer, to: engine.mainMixerNode, format: endFormat)
  }

  func start(
    position: TimeInterval,
    rate: Double,
    loop: Range<TimeInterval>?,
    completion: @escaping @Sendable () -> Void
  ) throws -> TimelineClock {
    for player in players {
      player.pitch.rate = Float(rate / player.clip.timelineRate)
    }
    engine.prepare()
    if !engine.isRunning {
      try engine.start()
    }
    guard engine.isRunning else {
      throw AudioTimeline.Failure.engineNotRunning
    }
    let latency = players.map { $0.node.outputPresentationLatency }.max() ?? 0
    let renderHostTime = mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.1)
    schedule(
      position: position,
      rate: rate,
      loop: loop,
      startTime: AVAudioTime(hostTime: renderHostTime),
      presentationLatency: latency,
      completion: completion
    )
    return TimelineClock(
      hostTime: renderHostTime + AVAudioTime.hostTime(forSeconds: latency),
      start: position,
      rate: rate,
      loop: loop,
      end: duration
    )
  }

  /// Sample-time starts are also used by the offline rendering integration tests.
  func schedule(
    position: TimeInterval,
    rate: Double,
    loop: Range<TimeInterval>?,
    startTime: AVAudioTime,
    presentationLatency: TimeInterval = 0,
    completion: @escaping @Sendable () -> Void = {}
  ) {
    for player in players {
      player.pitch.rate = Float(rate / player.clip.timelineRate)
      let time: AVAudioTime
      if startTime.isHostTimeValid {
        let delay = max(0, presentationLatency - player.node.outputPresentationLatency)
        time = AVAudioTime(hostTime: startTime.hostTime + AVAudioTime.hostTime(forSeconds: delay))
      } else {
        time = startTime
      }
      player.start(position: position, rate: rate, loop: loop, at: time)
    }
    if loop == nil {
      let buffer = AVAudioPCMBuffer(pcmFormat: endFormat, frameCapacity: 1)!
      buffer.frameLength = 1
      buffer.floatChannelData![0][0] = 0
      let end = AVAudioFramePosition(((duration - position) / rate * endFormat.sampleRate).rounded())
      endPlayer.scheduleBuffer(
        buffer,
        at: AVAudioTime(sampleTime: max(0, end), atRate: endFormat.sampleRate),
        completionCallbackType: .dataPlayedBack
      ) { _ in
        completion()
      }
      let time: AVAudioTime
      if startTime.isHostTimeValid {
        let delay = max(0, presentationLatency - endPlayer.outputPresentationLatency)
        time = AVAudioTime(hostTime: startTime.hostTime + AVAudioTime.hostTime(forSeconds: delay))
      } else {
        time = startTime
      }
      endPlayer.play(at: time)
    }
  }

  func renderOffline(
    _ frameCount: AVAudioFrameCount,
    to buffer: AVAudioPCMBuffer
  ) throws -> AVAudioEngineManualRenderingStatus {
    // Offline pulls can outrun asynchronous completion delivery. Refill from the render clock.
    let elapsed = Double(engine.manualRenderingSampleTime) / engine.manualRenderingFormat.sampleRate
    for player in players {
      player.scheduleAhead(elapsed: elapsed)
    }
    return try engine.renderOffline(frameCount, to: buffer)
  }

  func stopPlayers() {
    for player in players {
      player.stop()
    }
    endPlayer.stop()
  }

  func stop() {
    stopPlayers()
    engine.stop()
  }

  func setVolume(_ volume: Float, trackID: UUID) {
    for player in players where player.trackID == trackID {
      player.setVolume(volume)
    }
  }

}

// Every player scheduling, stop, and volume operation is serialized on its queue.
// Graph connections and pitch settings are changed only while this player is stopped.
private final class ClipPlayer: @unchecked Sendable {

  let clip: AudioTimeline.Clip
  let trackID: UUID
  let node = AVAudioPlayerNode()
  let pitch = AVAudioUnitTimePitch()
  let file: AVAudioFile

  private let queue = DispatchQueue(label: "AudioTimeline.ClipPlayer")
  private var generation = UUID()
  private var nextCycle = 0
  private var origin: TimeInterval = 0
  private var rate: Double = 1
  private var loop: Range<TimeInterval>?

  init(clip: AudioTimeline.Clip, track: AudioTimeline.Track, duration: TimeInterval) throws {
    self.clip = clip
    self.trackID = track.id
    self.file = try AVAudioFile(forReading: clip.url)
    let sampleRate = file.processingFormat.sampleRate
    guard duration / clip.timelineRate * sampleRate < Double(Int64.max) else {
      throw AudioTimeline.Failure.invalidDocument
    }
    let start = clip.sourceStart * sampleRate
    let count = clip.sourceDuration * sampleRate
    guard start.isFinite, count.isFinite,
      start >= 0, count >= 1, count <= Double(UInt32.max),
      start + count <= Double(file.length) + 0.5
    else {
      throw AudioTimeline.Failure.invalidAudioFile(clip.url)
    }
    if track.isMuted {
      node.volume = 0
    } else {
      node.volume = track.volume
    }
  }

  func start(position: TimeInterval, rate: Double, loop: Range<TimeInterval>?, at time: AVAudioTime) {
    queue.sync {
      generation = UUID()
      origin = position
      self.rate = rate
      self.loop = loop
      nextCycle = 0
      schedule(window: position..<max(position, loop?.upperBound ?? clip.end), offset: 0, cycle: nil)
      if loop != nil {
        // Keep three complete cycles queued; callbacks replenish the queue before they are heard.
        scheduleCycles(through: 2)
      }
      node.play(at: time)
    }
  }

  func scheduleAhead(elapsed: TimeInterval) {
    queue.sync {
      guard let loop else {
        return
      }
      let completed = Int(floor((elapsed * rate - (loop.upperBound - origin)) / (loop.upperBound - loop.lowerBound)))
      scheduleCycles(through: max(2, completed + 3))
    }
  }

  func stop() {
    queue.sync {
      generation = UUID()
      loop = nil
      node.stop()
    }
  }

  func setVolume(_ volume: Float) {
    queue.sync {
      node.volume = volume
    }
  }

  private func scheduleCycles(through lastCycle: Int) {
    guard let loop else {
      return
    }
    while nextCycle <= lastCycle {
      let cycle = nextCycle
      let offset = loop.upperBound - origin + Double(cycle) * (loop.upperBound - loop.lowerBound)
      nextCycle += 1
      schedule(window: loop, offset: offset, cycle: cycle)
    }
  }

  private func schedule(window: Range<TimeInterval>, offset: TimeInterval, cycle: Int?) {
    let start = max(window.lowerBound, clip.position)
    let end = min(window.upperBound, clip.end)
    guard end > start else {
      return
    }
    let sampleRate = file.processingFormat.sampleRate
    let sourceStart = AVAudioFramePosition((clip.sourceTime(at: start) * sampleRate).rounded())
    let sourceEnd = min(file.length, AVAudioFramePosition((clip.sourceTime(at: end) * sampleRate).rounded()))
    let count = sourceEnd - sourceStart
    guard count > 0 else {
      return
    }
    let delay = offset + start - window.lowerBound
    let sampleTime = AVAudioFramePosition((delay / clip.timelineRate * sampleRate).rounded())
    let generation = generation
    node.scheduleSegment(
      file,
      startingFrame: sourceStart,
      frameCount: AVAudioFrameCount(count),
      at: AVAudioTime(sampleTime: max(0, sampleTime), atRate: sampleRate),
      completionCallbackType: .dataRendered
    ) { [weak self] _ in
      guard let cycle, let self else {
        return
      }
      self.queue.async { [weak self] in
        guard let self, self.generation == generation else {
          return
        }
        self.scheduleCycles(through: cycle + 3)
      }
    }
  }

}
