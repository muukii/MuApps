import AVFAudio
import Foundation
import Observation

/// Owns the local audio clock, track playback, and timestamped microphone capture.
/// The host owns microphone permission, AVAudioSession, and durable file storage.
@MainActor
@Observable
public final class AudioTimeline {

  public enum Failure: Error {
    case invalidDocument
    case invalidPosition
    case invalidRate
    case invalidLoop
    case invalidAudioFile(URL)
    case unknownTrack
    case notPlaying
    case recordingInProgress
    case unavailableInput
    case engineNotRunning
    case missingInputTimestamp
  }

  public private(set) var document: Document
  public private(set) var isPlaying = false
  public private(set) var isRecording = false
  public private(set) var rate: Double = 1
  public private(set) var loopRange: Range<TimeInterval>?
  public private(set) var lastError: (any Error)?

  /// Read on the UI's refresh cycle; playback does not require a UI timer.
  public var position: TimeInterval {
    clock?.position(at: mach_absolute_time()) ?? pausedPosition
  }

  public var recordingError: (any Error)? {
    capture?.error ?? lastError
  }

  @ObservationIgnored private var graph: PlaybackGraph
  @ObservationIgnored private var clock: TimelineClock?
  @ObservationIgnored private var capture: RecordingCapture?
  @ObservationIgnored private var recordingTrackID: UUID?
  private var pausedPosition: TimeInterval = 0
  @ObservationIgnored private var configurationObserver: NSObjectProtocol?
  @ObservationIgnored private var observationID = UUID()
  @ObservationIgnored private var generation = UUID()

  public init(document: Document = .init()) throws {
    try document.validate()
    self.document = document
    self.graph = try PlaybackGraph(document: document)
    observeConfigurationChanges()
  }

  isolated deinit {
    if let configurationObserver {
      NotificationCenter.default.removeObserver(configurationObserver)
    }
    if capture != nil {
      graph.engine.inputNode.removeTap(onBus: 0)
      _ = try? capture?.finish()
    }
    graph.stop()
  }

  /// Replaces the document while paused at zero. Stop recording before loading another document.
  public func load(_ document: Document) throws {
    guard !isRecording else {
      throw Failure.recordingInProgress
    }
    try document.validate()
    let replacement = try PlaybackGraph(document: document)
    pause()
    graph.stop()
    graph = replacement
    self.document = document
    loopRange = nil
    pausedPosition = 0
    observeConfigurationChanges()
  }

  public func play() throws {
    guard !isPlaying else {
      return
    }
    guard document.duration > 0 else {
      throw Failure.invalidDocument
    }
    var start = pausedPosition
    if let loopRange, !loopRange.contains(start) {
      start = loopRange.lowerBound
    } else if start >= document.duration {
      start = 0
    }
    try startPlayback(at: start)
  }

  /// Suspends capture without disarming it. Resume creates a new mapped recording region.
  public func pause() {
    let current = position
    capture?.setClock(nil)
    clock = nil
    pausedPosition = current
    isPlaying = false
    generation = UUID()
    graph.stopPlayers()
  }

  /// Finalizes capture and releases audio I/O before the host deactivates its audio session.
  /// Preserves the paused position, rate, loop, and document for the next play.
  public func suspend() throws {
    pause()
    defer { graph.engine.stop() }
    if isRecording {
      try stopRecording()
    }
  }

  public func seek(to position: TimeInterval) throws {
    guard position.isFinite, (0...document.duration).contains(position) else {
      throw Failure.invalidPosition
    }
    let wasPlaying = isPlaying
    pause()
    pausedPosition = position
    if wasPlaying, position < document.duration {
      try play()
    }
  }

  public func setRate(_ rate: Double) throws {
    guard rate.isFinite, (0.25...4).contains(rate) else {
      throw Failure.invalidRate
    }
    guard rate != self.rate else {
      return
    }
    let wasPlaying = isPlaying
    pause()
    self.rate = rate
    if wasPlaying {
      try play()
    }
  }

  /// Loops are half-open, at least 100 ms long, and contained in the document.
  public func setLoop(_ range: Range<TimeInterval>?) throws {
    if let range {
      guard range.lowerBound.isFinite, range.upperBound.isFinite,
        range.lowerBound >= 0, range.upperBound <= document.duration,
        !range.isEmpty, range.upperBound >= (range.lowerBound + 0.1).nextDown
      else {
        throw Failure.invalidLoop
      }
    }
    guard range != loopRange else {
      return
    }
    let wasPlaying = isPlaying
    pause()
    loopRange = range
    if wasPlaying {
      try play()
    }
  }

  public func setVolume(_ volume: Float, isMuted: Bool = false, trackID: UUID) throws {
    guard volume.isFinite, (0...1).contains(volume) else {
      throw Failure.invalidDocument
    }
    guard let index = document.tracks.firstIndex(where: { $0.id == trackID }) else {
      throw Failure.unknownTrack
    }
    document.tracks[index].volume = volume
    document.tracks[index].isMuted = isMuted
    if isMuted {
      graph.setVolume(0, trackID: trackID)
    } else {
      graph.setVolume(volume, trackID: trackID)
    }
  }

  /// Appends mapped regions to an existing track when stopped. Never monitors the mic to output.
  /// Use headphones. The host must grant permission and configure full-duplex audio first.
  public func startRecording(
    to url: URL,
    trackID: UUID,
    alignmentOffset: TimeInterval = 0
  ) throws {
    guard !isRecording else {
      throw Failure.recordingInProgress
    }
    guard isPlaying, let clock else {
      throw Failure.notPlaying
    }
    guard document.tracks.contains(where: { $0.id == trackID }) else {
      throw Failure.unknownTrack
    }
    guard url.isFileURL, url.pathExtension.lowercased() == "caf", alignmentOffset.isFinite,
      !FileManager.default.fileExists(atPath: url.path)
    else {
      throw Failure.invalidAudioFile(url)
    }
    let input = graph.engine.inputNode
    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else {
      throw Failure.unavailableInput
    }
    let capture = try RecordingCapture(url: url, format: format, alignmentOffset: alignmentOffset)
    capture.setClock(clock, notBefore: mach_absolute_time())
    input.installTap(onBus: 0, bufferSize: 4096, format: format) { @Sendable buffer, time in
      capture.consume(buffer, at: time)
    }
    self.capture = capture
    lastError = nil
    recordingTrackID = trackID
    isRecording = true
  }

  /// Finalizes the CAF and adds its clips to the document. The host retains/deletes the file.
  @discardableResult
  public func stopRecording() throws -> [Clip] {
    guard let capture, let trackID = recordingTrackID else {
      return []
    }
    let wasPlaying = isPlaying
    pause()
    graph.engine.inputNode.removeTap(onBus: 0)
    self.capture = nil
    recordingTrackID = nil
    isRecording = false
    let clips = try capture.finish()
    var updated = document
    let index = updated.tracks.firstIndex(where: { $0.id == trackID })!
    updated.tracks[index].clips.append(contentsOf: clips)
    let replacement = try PlaybackGraph(document: updated)
    graph.stop()
    graph = replacement
    document = updated
    observeConfigurationChanges()
    if wasPlaying {
      try play()
    }
    return clips
  }

  private func startPlayback(at position: TimeInterval) throws {
    let generation = UUID()
    self.generation = generation
    let clock = try graph.start(position: position, rate: rate, loop: loopRange) { [weak self] in
      Task { @MainActor [weak self] in
        guard let self, self.generation == generation else {
          return
        }
        self.pause()
        self.pausedPosition = self.document.duration
      }
    }
    self.clock = clock
    pausedPosition = position
    capture?.setClock(clock)
    isPlaying = true
  }

  private func observeConfigurationChanges() {
    if let configurationObserver {
      NotificationCenter.default.removeObserver(configurationObserver)
    }
    let observationID = UUID()
    self.observationID = observationID
    configurationObserver = NotificationCenter.default.addObserver(
      forName: .AVAudioEngineConfigurationChange,
      object: graph.engine,
      queue: nil
    ) { [weak self] _ in
      Task { @MainActor [weak self] in
        guard let self, self.observationID == observationID else {
          return
        }
        self.pause()
        do {
          if self.isRecording {
            try self.stopRecording()
          } else {
            let replacement = try PlaybackGraph(document: self.document)
            self.graph.stop()
            self.graph = replacement
            self.observeConfigurationChanges()
          }
        } catch {
          self.lastError = error
          self.graph.stop()
        }
      }
    }
  }

}

struct TimelineClock: Sendable {

  let hostTime: UInt64
  let start: TimeInterval
  let rate: Double
  let loop: Range<TimeInterval>?
  let end: TimeInterval

  func elapsed(at time: UInt64) -> TimeInterval {
    if time >= hostTime {
      return AVAudioTime.seconds(forHostTime: time - hostTime)
    }
    return -AVAudioTime.seconds(forHostTime: hostTime - time)
  }

  func unwrappedPosition(at time: UInt64) -> TimeInterval {
    start + elapsed(at: time) * rate
  }

  func position(at time: UInt64) -> TimeInterval {
    let value = max(start, unwrappedPosition(at: time))
    if let loop {
      let length = loop.upperBound - loop.lowerBound
      return loop.lowerBound + (value - loop.lowerBound).truncatingRemainder(dividingBy: length)
    }
    return min(end, value)
  }

}
