import AVFoundation

/// The session side. Owns the session, the devices, the outputs, both rotation coordinators,
/// the readiness coordinator, in-flight photo delegates keyed by `uniqueID`, Camera Control
/// controls and their delegate, and the interruption and runtime-error observers.
@CaptureActor
final class CameraEngine: CameraBackend {
  let configuration: EngineConfiguration
  let events: AsyncStream<EngineEvent>.Continuation
  private let intentBox: IntentBox
  private(set) weak var camera: Camera?

  /// The configured session, from the first `.start` until the lane ends.
  var rig: Rig?
  /// The intent the device has, so a reconcile writes only the difference.
  var applied: DeviceIntent?
  /// A lens whose switch failed. An intent still naming it is the one that failed, not a retry,
  /// so it isn't tried again until the intent names another lens.
  var failedLensID: CameraLens.ID?
  /// A scope wants the session running.
  var isStarted = false
  /// Priority exposure on a device without native priority modes. Every assignment makes a
  /// steering write still in flight stale, so its completion no longer clears the gate: the
  /// completion never fires once the device stops producing buffers (a lens switch, a stop).
  var steering: ExposureSteeringMode? {
    didSet {
      steeringGeneration += 1
      isSteeringWriteInFlight = false
    }
  }
  var steeringGeneration = 0
  var isSteeringWriteInFlight = false
  /// Delegates must stay alive until their request finishes.
  private var inFlight: [Int64: PhotoCaptureDelegate] = [:]
  /// Requests the output has but hasn't exposed yet. A session change can still fail them.
  private var awaitingCapture: Set<Int64> = []
  private var stopWaiters: [CheckedContinuation<Void, Never>] = []
  private var captureWaiters: [CheckedContinuation<Void, Never>] = []
  private var observers: [any NSObjectProtocol] = []

  nonisolated init(
    camera: Camera,
    configuration: EngineConfiguration,
    intentBox: IntentBox,
    events: AsyncStream<EngineEvent>.Continuation
  ) {
    self.camera = camera
    self.configuration = configuration
    self.intentBox = intentBox
    self.events = events
  }

  var intent: DeviceIntent {
    intentBox.value
  }

  /// Drains the lane in order until the stream ends.
  func drain(_ commands: AsyncStream<LaneCommand>) async {
    for await command in commands {
      switch command {
      case .start: start()
      case .stop: await stop()
      case .reconcile:
        await settleCapturesBeforeLensSwitch()
        reconcile(full: false)
      case .capturePhoto(let request): capture(request)
      }
    }
    tearDown()
  }

  /// Reconfiguring the session can fail a request still waiting for its exposure, so a lens
  /// switch waits until every request has passed `didCapturePhotoFor`. Captured requests keep
  /// processing across the swap. The lane waits too, so a press queued behind the switch still
  /// lands on the new lens.
  private func settleCapturesBeforeLensSwitch() async {
    guard isStarted, let rig, lensToSwitch(for: intent, rig: rig) != nil else { return }
    while !awaitingCapture.isEmpty {
      await withCheckedContinuation { captureWaiters.append($0) }
    }
  }

  // MARK: Lifecycle

  private func start() {
    isStarted = true
    if rig == nil {
      CapturedFileStore.sweepOrphans()
      do {
        rig = try configureRig()
      } catch {
        isStarted = false
        events.yield(.status(.unavailable(error.unavailableReason)))
        return
      }
    }
    guard let rig else { return }
    if !rig.session.isRunning {
      rig.session.startRunning()
    }
    reconcile(full: true)
    events.yield(.status(.available(isInterrupted(rig.session) ? .interrupted(.other) : .running)))
  }

  private func isInterrupted(_ session: AVCaptureSession) -> Bool {
    #if os(iOS)
    session.isInterrupted
    #else
    false
    #endif
  }

  /// Waits for every photo that began, so it still delivers, then stops the session. With no
  /// rig the start failed, and the status stays `.unavailable`.
  private func stop() async {
    isStarted = false
    guard rig != nil else { return }
    while !inFlight.isEmpty {
      await withCheckedContinuation { stopWaiters.append($0) }
    }
    if let rig, rig.session.isRunning {
      rig.session.stopRunning()
    }
    applied = nil
    steering = nil
    events.yield(.status(.available(.stopped)))
  }

  private func tearDown() {
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
    observers = []
    guard let rig else { return }
    disconnect(rig.connection, from: rig.session)
    rig.connection = nil
    if rig.session.isRunning {
      rig.session.stopRunning()
    }
    self.rig = nil
  }

  // MARK: Configuration

  /// Discovers the cameras, configures the session with the intended lens in one transaction,
  /// and publishes the facts and the preview. Nothing runs yet.
  private func configureRig() throws(ConfigurationError) -> Rig {
    let discovery = DeviceDiscovery.discover()
    let lenses = LensDiscovery.lenses(from: discovery.facts, selection: configuration.lensSelection)
    let facts = DeviceFacts(
      positions: LensResolution.positions(of: lenses),
      lenses: lenses,
      defaultLensID: discovery.defaultID
    )
    guard
      let lens = LensResolution.lens(for: intent, in: lenses, preferredID: facts.defaultLensID),
      let device = discovery.devices[lens.deviceID]
    else { throw .noCamera }

    let session = AVCaptureSession()
    let photoOutput = AVCapturePhotoOutput()
    session.beginConfiguration()
    session.sessionPreset = .photo
    guard session.canAddOutput(photoOutput) else {
      session.commitConfiguration()
      throw .cannotAddPhotoOutput
    }
    session.addOutput(photoOutput)
    let input: AVCaptureDeviceInput
    do {
      input = try AVCaptureDeviceInput(device: device)
    } catch {
      session.commitConfiguration()
      throw .cannotAddInput(error.localizedDescription)
    }
    guard session.canAddInput(input) else {
      session.commitConfiguration()
      throw .cannotAddInput("The camera could not be connected to the capture session.")
    }
    session.addInput(input)
    prepareOutput(photoOutput, for: device)
    let rig = Rig(session: session, photoOutput: photoOutput, devices: discovery.devices, facts: facts)
    rig.connection = connect(lens, device: device, input: input, rig: rig)
    session.commitConfiguration()

    if let camera {
      events.yield(.readinessTracker(HardwareReadinessTracker(photoOutput: photoOutput, camera: camera)))
    }
    observe(session)
    publishFacts(rig)
    events.yield(.preview(.video(session: session, device: device)))
    return rig
  }

  /// Everything that belongs to the connected camera. ProRAW support and the largest photo size
  /// come from the camera's format, so this runs whenever the camera changes.
  func prepareOutput(_ photoOutput: AVCapturePhotoOutput, for device: AVCaptureDevice) {
    #if os(iOS)
    photoOutput.isAppleProRAWEnabled = configuration.photo.wantsProRAW && photoOutput.isAppleProRAWSupported
    #endif
    if let largest = resolutions(of: device).last {
      photoOutput.maxPhotoDimensions = CMVideoDimensions(width: Int32(largest.width), height: Int32(largest.height))
    }
    photoOutput.maxPhotoQualityPrioritization = configuration.photo.qualityPrioritization
    photoOutput.isZeroShutterLagEnabled = photoOutput.isZeroShutterLagSupported
    // Lets the next capture start while the previous photo is still processing.
    photoOutput.isResponsiveCaptureEnabled = photoOutput.isResponsiveCaptureSupported
    // Trades quality for rate under rapid presses, which a RAW shooter did not ask for.
    photoOutput.isFastCapturePrioritizationEnabled =
      photoOutput.isFastCapturePrioritizationSupported && !configuration.photo.wantsProRAW
  }

  func resolutions(of device: AVCaptureDevice) -> [PhotoResolution] {
    PhotoResolutionSelection.resolutions(
      from: device.activeFormat.supportedMaxPhotoDimensions.map { PhotoResolution(width: Int($0.width), height: Int($0.height)) })
  }

  func publishFacts(_ rig: Rig) {
    var facts = rig.facts
    facts.connected = rig.connection.map { DeviceDiscovery.connectedDevice(lens: $0.lens, device: $0.device, photoOutput: rig.photoOutput, options: configuration.photo, resolutions: resolutions(of: $0.device)) }
    events.yield(.facts(facts))
  }

  // MARK: Interruptions

  private func observe(_ session: AVCaptureSession) {
    let center = NotificationCenter.default
    observers.append(
      center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] note in
        var reason: Int?
        #if os(iOS)
        reason = (note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber)?.intValue
        #endif
        Task { @CaptureActor in self?.sessionWasInterrupted(reasonRawValue: reason) }
      })
    observers.append(
      center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) { [weak self] _ in
        Task { @CaptureActor in self?.sessionInterruptionEnded() }
      })
    observers.append(
      center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] note in
        let error = note.userInfo?[AVCaptureSessionErrorKey] as? NSError
        let code = error?.code
        let message = error?.localizedDescription ?? "The capture session reported an error."
        Task { @CaptureActor in self?.sessionRuntimeError(code: code, message: message) }
      })
  }

  private func sessionWasInterrupted(reasonRawValue: Int?) {
    guard isStarted else { return }
    events.yield(.status(.available(.interrupted(CameraStatus.Interruption(reasonRawValue: reasonRawValue)))))
  }

  /// Another app may have used the camera meanwhile, so the whole intent is applied again.
  private func sessionInterruptionEnded() {
    guard isStarted, let rig else { return }
    if !rig.session.isRunning {
      rig.session.startRunning()
    }
    reconcile(full: true)
    events.yield(.status(.available(.running)))
  }

  private func sessionRuntimeError(code: Int?, message: String) {
    guard isStarted, let rig else { return }
    switch RuntimeErrorPolicy.response(toErrorCode: code) {
    case .restart:
      if !rig.session.isRunning {
        rig.session.startRunning()
      }
      reconcile(full: true)
      events.yield(.status(.available(.running)))
    case .report:
      events.yield(.failure(CameraFailure(kind: .deviceConfiguration, message: message)))
    }
  }

  // MARK: Capture

  private func capture(_ request: PhotoRequest) {
    guard
      isStarted, let rig, let connection = rig.connection, let camera, rig.session.isRunning,
      let videoConnection = rig.photoOutput.connection(with: .video)
    else {
      couldNotStart(request, "The camera is not running.")
      return
    }
    // A lens swap queued ahead of this press may have landed on another camera, so the output
    // gets a copy of the tracked settings resolved against the connected one. The copy keeps
    // the app's customizations and has a newer uniqueID, which ends the readiness tracking of
    // the original when it reaches the output.
    let settings = AVCapturePhotoSettings(from: request.settings)
    #if os(iOS)
    if settings.rawPhotoPixelFormatType != 0, !rig.photoOutput.availableRawPhotoPixelFormatTypes.contains(settings.rawPhotoPixelFormatType) {
      couldNotStart(request, "The selected camera does not deliver Apple ProRAW.")
      return
    }
    #endif
    let ceiling = rig.photoOutput.maxPhotoDimensions
    let shot = request.shot.resolved(
      flashModes: Set(rig.photoOutput.supportedFlashModes.compactMap(FlashMode.init)),
      offered: PhotoResolutionSelection.offered(resolutions(of: connection.device), crop: connection.lens.crop),
      ceiling: ceiling.width > 0 && ceiling.height > 0 ? PhotoResolution(width: Int(ceiling.width), height: Int(ceiling.height)) : nil)
    PhotoSettingsBuilder.apply(shot, to: settings)

    // Portrait UI or not, the photo records how the phone was held.
    let angle = connection.captureRotation.videoRotationAngleForHorizonLevelCapture
    if videoConnection.isVideoRotationAngleSupported(angle) {
      videoConnection.videoRotationAngle = angle
    }
    if videoConnection.isVideoMirroringSupported {
      videoConnection.automaticallyAdjustsVideoMirroring = false
      videoConnection.isVideoMirrored = shot.isMirrored
    }

    let delegate = PhotoCaptureDelegate(shot: shot, uniqueID: settings.uniqueID, camera: camera) { [weak self] uniqueID, progress in
      Task { @CaptureActor in self?.captureDidProgress(uniqueID, progress) }
    }
    inFlight[settings.uniqueID] = delegate
    awaitingCapture.insert(settings.uniqueID)
    rig.photoOutput.capturePhoto(with: settings, delegate: delegate)
  }

  private func couldNotStart(_ request: PhotoRequest, _ message: String) {
    Task { @MainActor [camera] in
      camera?.captureCouldNotStart(uniqueID: request.uniqueID, message: message)
    }
  }

  private func captureDidProgress(_ uniqueID: Int64, _ progress: CaptureProgress) {
    awaitingCapture.remove(uniqueID)
    if case .finished = progress {
      inFlight[uniqueID] = nil
    }
    if awaitingCapture.isEmpty {
      Self.resume(&captureWaiters)
    }
    if inFlight.isEmpty {
      Self.resume(&stopWaiters)
    }
  }

  private static func resume(_ waiters: inout [CheckedContinuation<Void, Never>]) {
    let resumed = waiters
    waiters = []
    for waiter in resumed {
      waiter.resume()
    }
  }
}

/// The configured session and everything hung on it.
@CaptureActor
final class Rig {
  let session: AVCaptureSession
  let photoOutput: AVCapturePhotoOutput
  /// Every physical camera by `uniqueID`.
  let devices: [String: AVCaptureDevice]
  /// Positions, lenses, and the default lens; the connected device is added when published.
  let facts: DeviceFacts
  var connection: DeviceConnection?
  #if os(iOS)
  var controlsDelegate: ControlsDelegate?
  #endif

  init(session: AVCaptureSession, photoOutput: AVCapturePhotoOutput, devices: [String: AVCaptureDevice], facts: DeviceFacts) {
    self.session = session
    self.photoOutput = photoOutput
    self.devices = devices
    self.facts = facts
  }
}

/// The connected lens and what follows its device: the input, the capture rotation
/// coordinator, the readings monitor, the subject-area observer, and Camera Control.
@CaptureActor
final class DeviceConnection {
  let lens: CameraLens
  let device: AVCaptureDevice
  let input: AVCaptureDeviceInput
  let captureRotation: AVCaptureDevice.RotationCoordinator
  let readings: DeviceReadingsMonitor
  var subjectAreaObserver: (any NSObjectProtocol)?
  var controls: [AVCaptureControl] = []
  var controlSliders = HardwareSliders()

  init(lens: CameraLens, device: AVCaptureDevice, input: AVCaptureDeviceInput, readings: DeviceReadingsMonitor) {
    self.lens = lens
    self.device = device
    self.input = input
    self.captureRotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
    self.readings = readings
  }
}

enum ExposureSteeringMode: Sendable, Hashable {
  /// The shutter speed is fixed; ISO follows the meter.
  case iso(holding: ShutterSpeed)
  /// The ISO is fixed; the shutter speed follows the meter.
  case shutterSpeed(holding: ISO)
}

enum ConfigurationError: Error {
  case noCamera
  case cannotAddInput(String)
  case cannotAddPhotoOutput

  var unavailableReason: CameraStatus.UnavailableReason {
    switch self {
    case .noCamera: .noCamera
    case .cannotAddInput(let message): .configurationFailed(message)
    case .cannotAddPhotoOutput: .configurationFailed("The photo output could not be connected to the capture session.")
    }
  }
}
