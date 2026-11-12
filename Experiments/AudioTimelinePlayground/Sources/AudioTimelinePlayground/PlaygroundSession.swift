import AudioTimeline
import AVFAudio
import Foundation
import Observation

@MainActor
@Observable
final class PlaygroundSession {

  let timeline: AudioTimeline
  var recordingTrackID: UUID?
  var errorMessage: String?
  private(set) var status = "Ready"
  private(set) var hasLoadedSession = false

  private let directory: URL
  @ObservationIgnored private var recordingRequestID = UUID()

  private var mediaDirectory: URL {
    directory.appendingPathComponent("Media", isDirectory: true)
  }

  private var documentURL: URL {
    directory.appendingPathComponent("document.json")
  }

  init(directory: URL = .documentsDirectory) throws {
    self.directory = directory
    timeline = try AudioTimeline()
    try FileManager.default.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
  }

  func open() throws {
    if FileManager.default.fileExists(atPath: documentURL.path) {
      try restore()
    } else {
      try useDemo()
      try save()
    }
  }

  func useDemo() throws {
    guard !timeline.isRecording else {
      throw AudioTimeline.Failure.recordingInProgress
    }
    let url = mediaDirectory.appendingPathComponent("demo-\(UUID()).caf")
    try writeDemo(to: url)
    let voice = AudioTimeline.Track(name: "Microphone")
    let document = AudioTimeline.Document(tracks: [
      .init(name: "Demo · 120 BPM", volume: 0.5, clips: [
        .init(url: url, sourceDuration: 16),
      ]),
      voice,
    ])
    try timeline.load(document)
    try timeline.setRate(1)
    hasLoadedSession = true
    recordingTrackID = voice.id
    status = "16-second demo loaded"
  }

  func importAudio(from url: URL) throws {
    let hasAccess = url.startAccessingSecurityScopedResource()
    defer {
      if hasAccess {
        url.stopAccessingSecurityScopedResource()
      }
    }
    let destination = mediaDirectory.appendingPathComponent(UUID().uuidString)
      .appendingPathExtension(url.pathExtension)
    try FileManager.default.copyItem(at: url, to: destination)
    do {
      let file = try AVAudioFile(forReading: destination)
      let duration = Double(file.length) / file.processingFormat.sampleRate
      guard duration.isFinite, duration > 0 else {
        throw AudioTimeline.Failure.invalidAudioFile(url)
      }
      var document = timeline.document
      document.tracks.append(.init(name: url.deletingPathExtension().lastPathComponent, clips: [
        .init(url: destination, sourceDuration: duration),
      ]))
      try apply(document)
      status = "Audio copied into this session"
    } catch {
      try? FileManager.default.removeItem(at: destination)
      throw error
    }
  }

  func addTrack() throws {
    var document = timeline.document
    let track = AudioTimeline.Track(name: "Take track \(document.tracks.count + 1)")
    document.tracks.append(track)
    try apply(document)
    recordingTrackID = track.id
  }

  func removeTrack(_ id: UUID) throws {
    var document = timeline.document
    document.tracks.removeAll { $0.id == id }
    try apply(document)
  }

  func moveClip(_ id: UUID, to position: TimeInterval) throws {
    var document = timeline.document
    for trackIndex in document.tracks.indices {
      if let index = document.tracks[trackIndex].clips.firstIndex(where: { $0.id == id }) {
        document.tracks[trackIndex].clips[index].position = position
        try apply(document)
        return
      }
    }
  }

  func removeClip(_ id: UUID) throws {
    var document = timeline.document
    for index in document.tracks.indices {
      document.tracks[index].clips.removeAll { $0.id == id }
    }
    try apply(document)
  }

  func togglePlayback() throws {
    if timeline.isPlaying {
      timeline.pause()
    } else {
      try activateAudioSession()
      try timeline.play()
    }
  }

  func startRecording(alignmentOffset: TimeInterval) async throws {
    let requestID = UUID()
    recordingRequestID = requestID
    guard let recordingTrackID else {
      throw AudioTimeline.Failure.unknownTrack
    }
    guard await AVAudioApplication.requestRecordPermission() else {
      throw SessionError.microphonePermissionDenied
    }
    try Task.checkCancellation()
    guard recordingRequestID == requestID else {
      throw CancellationError()
    }
    try activateAudioSession()
    try timeline.play()
    let url = mediaDirectory.appendingPathComponent("take-\(UUID()).caf")
    try timeline.startRecording(to: url, trackID: recordingTrackID, alignmentOffset: alignmentOffset)
    status = "Recording · pause, seek, rate and loop remain available"
  }

  func finishRecording() throws {
    timeline.pause()
    let clips = try timeline.stopRecording()
    try save()
    status = "Saved take · \(clips.count) mapped region(s)"
  }

  func save() throws {
    guard hasLoadedSession else {
      throw AudioTimeline.Failure.invalidDocument
    }
    guard !timeline.isRecording else {
      throw AudioTimeline.Failure.recordingInProgress
    }
    var document = timeline.document
    for trackIndex in document.tracks.indices {
      for clipIndex in document.tracks[trackIndex].clips.indices {
        // Persist filenames, since an iOS app's absolute container path can change.
        let file = document.tracks[trackIndex].clips[clipIndex].url.lastPathComponent
        document.tracks[trackIndex].clips[clipIndex].url = URL(string: file)!
      }
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(document).write(to: documentURL, options: .atomic)
    status = "Session saved on this device"
  }

  func restore() throws {
    var document = try JSONDecoder().decode(
      AudioTimeline.Document.self,
      from: Data(contentsOf: documentURL)
    )
    for trackIndex in document.tracks.indices {
      for clipIndex in document.tracks[trackIndex].clips.indices {
        let reference = document.tracks[trackIndex].clips[clipIndex].url
        guard reference.scheme == nil, reference.relativePath == reference.lastPathComponent else {
          throw SessionError.invalidMediaReference
        }
        document.tracks[trackIndex].clips[clipIndex].url = mediaDirectory
          .appendingPathComponent(reference.lastPathComponent)
      }
    }
    try timeline.load(document)
    try timeline.setRate(1)
    hasLoadedSession = true
    recordingTrackID = document.tracks.last?.id
    status = "Saved session restored · paused at zero"
  }

  func suspend() {
    recordingRequestID = UUID()
    perform {
      try timeline.suspend()
      if hasLoadedSession {
        try save()
      }
    }
    perform {
      try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
  }

  func perform(_ action: () throws -> Void) {
    do {
      try action()
    } catch is CancellationError {
      // Leaving the screen or backgrounding cancels a pending permission request.
    } catch {
      switch error {
      case let failure as AudioTimeline.Failure:
        switch failure {
        case .invalidAudioFile(let url):
          errorMessage = "Cannot read audio: \(url.lastPathComponent). Check the file in Files."
        case .unknownTrack:
          errorMessage = "Select a recording track first."
        case .unavailableInput, .missingInputTimestamp:
          errorMessage = "Microphone input is unavailable or has no timestamp. Stop this take and check the audio route."
        case .engineNotRunning:
          errorMessage = "The audio engine could not start. Check the output route and try again."
        case .recordingInProgress:
          errorMessage = "Finish the current take before editing or replacing the session."
        case .invalidLoop:
          errorMessage = "Choose a loop at least 0.1 seconds long, within the session."
        case .invalidDocument, .invalidPosition, .invalidRate, .notPlaying:
          errorMessage = "The timeline cannot perform this action: \(failure)."
        }
      default:
        errorMessage = error.localizedDescription
      }
    }
  }

  private func apply(_ document: AudioTimeline.Document) throws {
    let position = timeline.position
    let loop = timeline.loopRange
    try timeline.load(document)
    hasLoadedSession = true
    if let loop, loop.upperBound <= document.duration {
      try timeline.setLoop(loop)
    }
    try timeline.seek(to: min(position, document.duration))
    if !document.tracks.contains(where: { $0.id == recordingTrackID }) {
      recordingTrackID = document.tracks.last?.id
    }
    status = "Track edits pause playback · save to keep changes"
  }

  private func activateAudioSession() throws {
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(
      .playAndRecord,
      mode: .default,
      options: [.defaultToSpeaker, .allowBluetoothHFP, .allowBluetoothA2DP]
    )
    try session.setActive(true)
  }

  private func writeDemo(to url: URL) throws {
    let sampleRate = 48_000.0
    let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000)!
    buffer.frameLength = buffer.frameCapacity
    let notes: [Double] = [261.63, 329.63, 392, 523.25, 440, 392, 329.63, 293.66]
    for second in 0..<16 {
      for frame in 0..<Int(buffer.frameLength) {
        let time = Double(second) + Double(frame) / sampleRate
        let beat = time.truncatingRemainder(dividingBy: 0.5)
        let envelope = max(0, min(beat / 0.01, (0.35 - beat) / 0.1, 1))
        let frequency = notes[Int(time * 2) % notes.count]
        buffer.floatChannelData![0][frame] = Float(
          0.25 * envelope * sin(2 * .pi * frequency * time)
        )
      }
      try file.write(from: buffer)
    }
  }

  private enum SessionError: LocalizedError {
    case microphonePermissionDenied
    case invalidMediaReference

    var errorDescription: String? {
      switch self {
      case .microphonePermissionDenied:
        "Microphone access is disabled. Enable it for AudioTimeline Playground in Settings."
      case .invalidMediaReference:
        "The saved session contains an invalid media reference. Its current files have been kept."
      }
    }
  }

}
