//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

@preconcurrency import AVFoundation
import VideoToolbox
import os

/// The color encoding Färg's camera writes into its recordings.
nonisolated enum CameraRecordingProfile: Equatable, Sendable {
  /// Apple Log 2 / Apple Wide Gamut, on cameras that offer it.
  case appleLog2
  /// Apple Log / BT.2020.
  case appleLog
  /// The camera's default color, on iPhones without Apple Log.
  case standard

  /// The Video Input that decodes this recording, or `nil` for As Recorded.
  ///
  /// Färg authored the recording, so this is the exact source encoding rather
  /// than an inference from movie metadata.
  var videoInputColorSpace: ColorSpaceDescriptor? {
    switch self {
    case .appleLog2:
      return .Apple.appleLog2WideGamut
    case .appleLog:
      return .Apple.appleLogBT2020
    case .standard:
      return nil
    }
  }

  fileprivate var captureColorSpace: AVCaptureColorSpace? {
    switch self {
    case .appleLog2:
      return .appleLog2
    case .appleLog:
      return .appleLog
    case .standard:
      return nil
    }
  }

  /// The 10-bit sample format that keeps Log code values intact, or `nil` to
  /// take the camera's default 8-bit buffers.
  fileprivate var tenBitPixelFormat: OSType? {
    switch self {
    case .appleLog2, .appleLog:
      return kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
    case .standard:
      return nil
    }
  }
}

/// Failures the camera reports while connecting its devices or recording.
nonisolated enum CameraRecorderError: LocalizedError, Sendable {
  case cameraUnavailable
  case cannotAddInput
  case cannotAddOutput
  /// The asset writer rejected the HEVC settings for this camera format.
  case hevcUnavailable
  /// The asset writer stopped without completing the movie file.
  case recordingFailed

  var errorDescription: String? {
    switch self {
    case .cameraUnavailable:
      return String(localized: "This device has no camera Färg can record with.")
    case .cannotAddInput:
      return String(localized: "The camera could not be connected.")
    case .cannotAddOutput:
      return String(localized: "The camera could not be prepared for recording.")
    case .hevcUnavailable:
      return String(localized: "This iPhone can't record this camera format as HEVC.")
    case .recordingFailed:
      return String(localized: "The recording could not be saved.")
    }
  }
}

/// A movie recorded by Färg's camera, cached while edits and exports read it.
///
/// The original is also saved to Photos, so this cached file is a working
/// copy: it is removed when the last ``VideoSource`` and the pending Photos
/// save release it.
nonisolated final class CameraRecordingFile: Sendable {

  let url: URL

  fileprivate init(url: URL) {
    self.url = url
  }

  deinit {
    try? FileManager.default.removeItem(at: url)
  }

  fileprivate static func makeURL() -> URL {
    let directory = FileManager.default.urls(
      for: .cachesDirectory,
      in: .userDomainMask
    )[0].appendingPathComponent("CameraRecordings", isDirectory: true)
    try? FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    return directory.appendingPathComponent("\(UUID().uuidString).mov")
  }
}

/// Owns the camera's capture session and writes each recording itself.
///
/// `AVCaptureMovieFileOutput` offers only ProRes for Apple Log formats, and
/// iOS 27 records ProRes only into Pro Video Storage. Färg therefore encodes
/// HEVC from the camera's sample buffers with an `AVAssetWriter`. The sample
/// buffer delegates run on this actor's own serial queue, so they read and
/// update the recording state synchronously.
actor CameraRecorder {

  /// Recordings shorter than this, in seconds, are treated as an accidental tap.
  nonisolated static let minimumRecordingDuration: TimeInterval = 0.5

  /// The session the preview layer displays. The preview only reads it.
  nonisolated let session = AVCaptureSession()

  /// The back wide camera, or `nil` where no camera exists, such as the
  /// Simulator. The preview reads it for its rotation coordinator.
  nonisolated let videoDevice = AVCaptureDevice.default(
    .builtInWideAngleCamera,
    for: .video,
    position: .back
  )

  nonisolated var unownedExecutor: UnownedSerialExecutor {
    sessionQueue.asUnownedSerialExecutor()
  }

  private nonisolated static let recordingFrameRate: Float64 = 30
  /// UHD keeps Log detail for grading without the size of open-gate formats.
  private nonisolated static let maximumRecordingWidth: Int32 = 3840
  /// About 50 Mbit/s at UHD 30 fps, leaving Log footage headroom for grading.
  private nonisolated static let bitsPerPixel: Double = 0.2

  private let sessionQueue = DispatchSerialQueue(
    label: "app.muukii.farg.camera-session"
  )
  private let videoDataOutput = AVCaptureVideoDataOutput()
  private let audioDataOutput = AVCaptureAudioDataOutput()
  private let logger = Logger(subsystem: "app.muukii.farg", category: "Camera")

  private var profile: CameraRecordingProfile?
  private var captureRotationCoordinator: AVCaptureDevice.RotationCoordinator?
  /// Kept alive here; the data outputs only point at it.
  private var sampleBufferRelay: SampleBufferRelay?
  /// The movie being written, from shutter press until release.
  private var activeRecording: MovieRecording?

  /// Connects the camera, the microphone, and the sample outputs, preferring
  /// Apple Log 2, then Apple Log, and reports the encoding recordings use.
  ///
  /// - Parameter includesAudio: Whether microphone access was granted.
  func configure(includesAudio: Bool) throws -> CameraRecordingProfile {
    if let profile {
      return profile
    }
    guard let videoDevice else {
      throw CameraRecorderError.cameraUnavailable
    }

    let relay = SampleBufferRelay(recorder: self)
    sampleBufferRelay = relay
    let profile = try connect(videoDevice, includesAudio: includesAudio, relay: relay)

    // The data output's pixel formats follow the committed active format.
    if let pixelFormat = profile.tenBitPixelFormat {
      if videoDataOutput.availableVideoPixelFormatTypes.contains(pixelFormat) {
        videoDataOutput.videoSettings = [
          kCVPixelBufferPixelFormatTypeKey as String: pixelFormat
        ]
      } else {
        logger.error("10-bit samples are unavailable; Log will be recorded in 8 bits.")
      }
    }
    if
      let connection = videoDataOutput.connection(with: .video),
      connection.isVideoStabilizationSupported
    {
      connection.preferredVideoStabilizationMode = .standard
    }
    captureRotationCoordinator = AVCaptureDevice.RotationCoordinator(
      device: videoDevice,
      previewLayer: nil
    )
    self.profile = profile
    return profile
  }

  func startRunning() {
    guard session.isRunning == false else { return }
    session.startRunning()
  }

  func stopRunning() {
    guard session.isRunning else { return }
    session.stopRunning()
  }

  /// Starts writing a new movie file. Each recording is its own file, so one
  /// hold of the shutter becomes one clip.
  ///
  /// The movie's timeline starts at the next video frame.
  func startRecording() throws {
    guard let profile, let videoDevice, activeRecording == nil else { return }

    let url = CameraRecordingFile.makeURL()
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)

    let dimensions = videoDevice.activeFormat.formatDescription.dimensions
    let videoSettings = Self.makeVideoSettings(
      dimensions: dimensions,
      isTenBit: profile.tenBitPixelFormat != nil
    )
    guard writer.canApply(outputSettings: videoSettings, forMediaType: .video) else {
      throw CameraRecorderError.hevcUnavailable
    }
    // Without AVVideoColorPropertiesKey the movie takes its color tags,
    // including the Apple Log transfer function, from the camera's buffers.
    let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
    videoInput.expectsMediaDataInRealTime = true
    if let captureRotationCoordinator {
      // The UI is portrait-only, but the movie plays back the way the phone
      // was held.
      videoInput.transform = Self.trackTransform(
        rotationAngle: captureRotationCoordinator.videoRotationAngleForHorizonLevelCapture,
        dimensions: dimensions
      )
    }
    writer.add(videoInput)

    var audioInput: AVAssetWriterInput?
    if
      audioDataOutput.connection(with: .audio) != nil,
      let audioSettings = audioDataOutput.recommendedAudioSettingsForAssetWriter(
        writingTo: .mov
      ) as? [String: Any]
    {
      let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
      input.expectsMediaDataInRealTime = true
      if writer.canAdd(input) {
        writer.add(input)
        audioInput = input
      }
    }

    guard writer.startWriting() else {
      throw writer.error ?? CameraRecorderError.recordingFailed
    }
    activeRecording = MovieRecording(
      url: url,
      writer: writer,
      videoInput: videoInput,
      audioInput: audioInput
    )
  }

  /// Stops the current recording and waits until its file is complete.
  ///
  /// - Returns: The finished movie, or `nil` when nothing was recording or
  ///   the shutter was released too soon to keep a clip.
  func stopRecording() async throws -> CameraRecordingFile? {
    guard let recording = activeRecording else { return nil }
    activeRecording = nil

    guard
      let startTime = recording.startTime,
      let lastVideoTime = recording.lastVideoTime,
      (lastVideoTime - startTime).seconds >= Self.minimumRecordingDuration
    else {
      // Cancelling deletes the partial file.
      recording.writer.cancelWriting()
      return nil
    }

    guard recording.writer.status == .writing else {
      logger.error(
        "The recording failed while writing: \(String(describing: recording.writer.error), privacy: .public)"
      )
      recording.writer.cancelWriting()
      throw recording.writer.error ?? CameraRecorderError.recordingFailed
    }

    recording.videoInput.markAsFinished()
    recording.audioInput?.markAsFinished()
    await recording.writer.finishWriting()

    guard recording.writer.status == .completed else {
      try? FileManager.default.removeItem(at: recording.url)
      throw recording.writer.error ?? CameraRecorderError.recordingFailed
    }
    return CameraRecordingFile(url: recording.url)
  }

  /// Appends one camera sample to the active recording.
  ///
  /// Runs synchronously on the session queue that also executes this actor.
  fileprivate func append(_ sampleBuffer: CMSampleBuffer, from output: AVCaptureOutput) {
    guard var recording = activeRecording, recording.writer.status == .writing else {
      return
    }
    let time = sampleBuffer.presentationTimeStamp

    if output === videoDataOutput {
      if recording.startTime == nil {
        recording.writer.startSession(atSourceTime: time)
        recording.startTime = time
        logColorAttachments(of: sampleBuffer)
      }
      if recording.videoInput.isReadyForMoreMediaData {
        recording.videoInput.append(sampleBuffer)
      } else {
        logger.debug("Dropped a video frame because the encoder is busy.")
      }
      recording.lastVideoTime = time
    } else if
      let audioInput = recording.audioInput,
      let startTime = recording.startTime,
      time >= startTime,
      audioInput.isReadyForMoreMediaData
    {
      // Audio before the first video frame would start before the timeline.
      audioInput.append(sampleBuffer)
    }

    activeRecording = recording
  }

  // MARK: - Private

  /// Adds the inputs and the sample outputs in one configuration, which
  /// commits when this returns.
  private func connect(
    _ videoDevice: AVCaptureDevice,
    includesAudio: Bool,
    relay: SampleBufferRelay
  ) throws -> CameraRecordingProfile {
    session.beginConfiguration()
    defer { session.commitConfiguration() }

    let videoInput = try AVCaptureDeviceInput(device: videoDevice)
    guard session.canAddInput(videoInput) else {
      throw CameraRecorderError.cannotAddInput
    }
    session.addInput(videoInput)

    // A recording keeps every frame; dropping late ones would leave gaps.
    videoDataOutput.alwaysDiscardsLateVideoFrames = false
    videoDataOutput.setSampleBufferDelegate(relay, queue: sessionQueue)
    guard session.canAddOutput(videoDataOutput) else {
      throw CameraRecorderError.cannotAddOutput
    }
    session.addOutput(videoDataOutput)

    if includesAudio, addMicrophone() {
      audioDataOutput.setSampleBufferDelegate(relay, queue: sessionQueue)
      if session.canAddOutput(audioDataOutput) {
        session.addOutput(audioDataOutput)
      }
    }

    let profile: CameraRecordingProfile
    if let logFormat = Self.preferredLogFormat(of: videoDevice) {
      // Automatic wide color would replace the Log color space with P3 or
      // HLG when this configuration commits.
      session.automaticallyConfiguresCaptureDeviceForWideColor = false
      session.sessionPreset = .inputPriority
      try apply(logFormat, to: videoDevice)
      profile = logFormat.profile
    } else {
      session.sessionPreset =
        session.canSetSessionPreset(.hd4K3840x2160) ? .hd4K3840x2160 : .high
      profile = .standard
    }
    return profile
  }

  /// - Returns: Whether the microphone is connected.
  private func addMicrophone() -> Bool {
    guard
      let microphone = AVCaptureDevice.default(for: .audio),
      let audioInput = try? AVCaptureDeviceInput(device: microphone),
      session.canAddInput(audioInput)
    else {
      logger.error("The microphone could not be connected; recording without audio.")
      return false
    }
    session.addInput(audioInput)
    return true
  }

  private func apply(_ logFormat: LogFormat, to device: AVCaptureDevice) throws {
    try device.lockForConfiguration()
    defer { device.unlockForConfiguration() }

    device.activeFormat = logFormat.format
    device.activeColorSpace = logFormat.colorSpace
    // Frame durations reset to the format's default when the format changes.
    let frameDuration = CMTime(
      value: 1,
      timescale: CMTimeScale(Self.recordingFrameRate)
    )
    device.activeVideoMinFrameDuration = frameDuration
    device.activeVideoMaxFrameDuration = frameDuration
  }

  /// Records what the camera tagged, which the movie inherits.
  private func logColorAttachments(of sampleBuffer: CMSampleBuffer) {
    guard
      let pixelBuffer = sampleBuffer.imageBuffer,
      let attachments = CVBufferCopyAttachments(pixelBuffer, .shouldPropagate)
        as? [String: Any]
    else {
      return
    }
    let colorKeys = [
      kCVImageBufferColorPrimariesKey,
      kCVImageBufferTransferFunctionKey,
      kCVImageBufferLogTransferFunctionKey,
      kCVImageBufferYCbCrMatrixKey,
    ].map { $0 as String }
    let colorAttachments = attachments.filter { colorKeys.contains($0.key) }
    logger.info(
      "First recorded frame: pixel format \(CVPixelBufferGetPixelFormatType(pixelBuffer), privacy: .public), color \(String(describing: colorAttachments), privacy: .public)"
    )
  }

  /// HEVC at a bit rate scaled to the frame size; 10-bit sources use Main10
  /// so Log code values are not truncated to 8 bits.
  private nonisolated static func makeVideoSettings(
    dimensions: CMVideoDimensions,
    isTenBit: Bool
  ) -> [String: Any] {
    let bitRate =
      Double(dimensions.width) * Double(dimensions.height) * recordingFrameRate
      * bitsPerPixel
    var compressionProperties: [String: Any] = [
      AVVideoAverageBitRateKey: Int(bitRate),
      AVVideoExpectedSourceFrameRateKey: recordingFrameRate,
    ]
    if isTenBit {
      compressionProperties[AVVideoProfileLevelKey] =
        kVTProfileLevel_HEVC_Main10_AutoLevel as String
    }
    return [
      AVVideoCodecKey: AVVideoCodecType.hevc,
      AVVideoWidthKey: Int(dimensions.width),
      AVVideoHeightKey: Int(dimensions.height),
      AVVideoCompressionPropertiesKey: compressionProperties,
    ]
  }

  /// The track transform for an unrotated sensor frame, in the same exact
  /// quarter-turn form the Camera app writes.
  private nonisolated static func trackTransform(
    rotationAngle: CGFloat,
    dimensions: CMVideoDimensions
  ) -> CGAffineTransform {
    let width = CGFloat(dimensions.width)
    let height = CGFloat(dimensions.height)
    switch Int(rotationAngle.rounded()) % 360 {
    case 90:
      return CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: height, ty: 0)
    case 180:
      return CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: width, ty: height)
    case 270:
      return CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: width)
    default:
      return .identity
    }
  }

  /// A camera format that records one of the Apple Log color spaces.
  private nonisolated struct LogFormat {
    let format: AVCaptureDevice.Format
    let profile: CameraRecordingProfile
    let colorSpace: AVCaptureColorSpace
  }

  /// Picks the largest format up to UHD that records at the camera frame
  /// rate in Apple Log 2, falling back to Apple Log.
  private nonisolated static func preferredLogFormat(
    of device: AVCaptureDevice
  ) -> LogFormat? {
    for profile in [CameraRecordingProfile.appleLog2, .appleLog] {
      guard let colorSpace = profile.captureColorSpace else { continue }

      let candidates = device.formats.filter { format in
        format.supportedColorSpaces.contains(colorSpace)
          && format.formatDescription.dimensions.width <= maximumRecordingWidth
          && format.videoSupportedFrameRateRanges.contains {
            $0.minFrameRate <= recordingFrameRate
              && recordingFrameRate <= $0.maxFrameRate
          }
      }
      // Among equally large formats, a binned one trades detail for low light.
      let preferred = candidates.max { lhs, rhs in
        let lhsArea = lhs.formatDescription.dimensions.area
        let rhsArea = rhs.formatDescription.dimensions.area
        if lhsArea != rhsArea {
          return lhsArea < rhsArea
        }
        return lhs.isVideoBinned && rhs.isVideoBinned == false
      }
      if let preferred {
        return LogFormat(format: preferred, profile: profile, colorSpace: colorSpace)
      }
    }
    return nil
  }
}

/// The writer state of one recording, owned by ``CameraRecorder``.
private nonisolated struct MovieRecording {
  let url: URL
  let writer: AVAssetWriter
  let videoInput: AVAssetWriterInput
  let audioInput: AVAssetWriterInput?
  /// The first video frame's time, where the movie's timeline starts.
  var startTime: CMTime?
  var lastVideoTime: CMTime?
}

/// Forwards camera samples to the recorder that owns the delegate queue.
private nonisolated final class SampleBufferRelay: NSObject,
  AVCaptureVideoDataOutputSampleBufferDelegate,
  AVCaptureAudioDataOutputSampleBufferDelegate
{
  private weak var recorder: CameraRecorder?

  init(recorder: CameraRecorder) {
    self.recorder = recorder
  }

  func captureOutput(
    _ output: AVCaptureOutput,
    didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    // The outputs deliver on the recorder's executor queue.
    recorder?.assumeIsolated { recorder in
      recorder.append(sampleBuffer, from: output)
    }
  }
}

extension CMVideoDimensions {

  fileprivate nonisolated var area: Int64 {
    Int64(width) * Int64(height)
  }
}
