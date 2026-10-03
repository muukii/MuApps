@preconcurrency import AVFoundation
import os

/// Failures the capture engine reports.
enum CaptureError: LocalizedError, Sendable {
  case cameraUnavailable
  case cannotAddInput
  case cannotAddPhotoOutput
  case notConfigured
  case missingPhotoData

  var errorDescription: String? {
    switch self {
    case .cameraUnavailable:
      return "No usable camera is available."
    case .cannotAddInput:
      return "The camera could not be connected to the capture session."
    case .cannotAddPhotoOutput:
      return "The photo output could not be connected to the capture session."
    case .notConfigured:
      return "The camera is not ready yet."
    case .missingPhotoData:
      return "The captured photo contained no image data."
    }
  }
}

/// Owns the capture session and runs every session and device mutation on
/// one serial queue, which AVFoundation requires because `startRunning()`
/// and configuration changes block.
actor CaptureService {

  /// The session the preview layer displays. The preview only reads it.
  nonisolated let session = AVCaptureSession()
  /// The physical back cameras, discovered once; empty where no camera
  /// exists, such as the Simulator. The preview reads the connected one for
  /// its rotation coordinator.
  nonisolated let cameraDevices: [BackCamera: AVCaptureDevice]
  /// The lens stops the cameras offer, from the widest.
  nonisolated let lensStops: [LensStop]
  /// The main camera's native stop (1×), where the session starts.
  nonisolated let initialLensStop: LensStop?

  nonisolated var unownedExecutor: UnownedSerialExecutor {
    sessionQueue.asUnownedSerialExecutor()
  }

  private let sessionQueue = DispatchSerialQueue(label: "app.muukii.fil.capture-session")
  private let photoOutput = AVCapturePhotoOutput()
  private let logger = Logger(subsystem: "app.muukii.fil", category: "Capture")

  private var cameraInput: AVCaptureDeviceInput?
  private var lensCapabilities: LensCapabilities?
  private var captureRotationCoordinator: AVCaptureDevice.RotationCoordinator?
  private var readinessCoordinator: AVCapturePhotoOutputReadinessCoordinator?
  private var subjectAreaObserver: (any NSObjectProtocol)?
  /// Delegates must stay alive until their request finishes.
  private var inFlightProcessors: [Int64: PhotoCaptureProcessor] = [:]

  init() {
    let discovery = Self.discoverBackCameras()
    cameraDevices = discovery.devices
    lensStops = discovery.lensStops
    initialLensStop =
      discovery.lensStops.first { $0.camera == .wide && !$0.isCrop }
      ?? discovery.lensStops.first
  }

  /// Connects the lens stop's camera to a photo output configured for Apple
  /// ProRAW when available, and reports what it can capture.
  ///
  /// Configuration happens before the session starts running, so each change
  /// applies immediately without a configuration transaction.
  func configure(
    at lensStop: LensStop,
    readinessMonitor: CaptureReadinessMonitor
  ) throws -> LensCapabilities {
    if let lensCapabilities {
      return lensCapabilities
    }

    guard let device = cameraDevices[lensStop.camera] else {
      throw CaptureError.cameraUnavailable
    }

    let input = try AVCaptureDeviceInput(device: device)
    session.sessionPreset = .photo
    guard session.canAddInput(input) else {
      throw CaptureError.cannotAddInput
    }
    session.addInput(input)
    cameraInput = input

    guard session.canAddOutput(photoOutput) else {
      throw CaptureError.cannotAddPhotoOutput
    }
    session.addOutput(photoOutput)
    prepareForCapture(with: device)

    let readinessCoordinator = AVCapturePhotoOutputReadinessCoordinator(photoOutput: photoOutput)
    readinessCoordinator.delegate = readinessMonitor
    self.readinessCoordinator = readinessCoordinator

    applyZoomFactor(lensStop.cameraZoomFactor, to: device)
    let lensCapabilities = makeLensCapabilities(for: device, at: lensStop)
    self.lensCapabilities = lensCapabilities
    return lensCapabilities
  }

  /// There is no matching stop: AVFoundation interrupts the session while the
  /// app is in the background and resumes it on return.
  func startRunning() {
    guard !session.isRunning else { return }
    session.startRunning()
  }

  /// Connects the lens stop's camera, swapping the session input when the
  /// stop belongs to a different camera, and reports what it can capture.
  func select(_ lensStop: LensStop) throws -> LensCapabilities {
    guard let device = cameraDevices[lensStop.camera] else {
      throw CaptureError.cameraUnavailable
    }

    if let cameraInput, cameraInput.device !== device {
      let input = try AVCaptureDeviceInput(device: device)
      let previewConnection = session.connections.first { $0.videoPreviewLayer != nil }
      let previewRotationAngle = previewConnection?.videoRotationAngle

      session.beginConfiguration()
      defer { session.commitConfiguration() }

      session.removeInput(cameraInput)
      guard session.canAddInput(input) else {
        session.addInput(cameraInput)
        throw CaptureError.cannotAddInput
      }
      session.addInput(input)
      self.cameraInput = input

      // The new input gets a new preview connection with the default
      // rotation. Carrying the angle over inside the transaction keeps the
      // preview from flashing sideways until the preview's own rotation
      // coordinator catches up.
      if
        let previewRotationAngle,
        let newPreviewConnection = session.connections.first(where: { $0.videoPreviewLayer != nil }),
        newPreviewConnection.isVideoRotationAngleSupported(previewRotationAngle)
      {
        newPreviewConnection.videoRotationAngle = previewRotationAngle
      }

      prepareForCapture(with: device)
    }

    applyZoomFactor(lensStop.cameraZoomFactor, to: device)
    let lensCapabilities = makeLensCapabilities(for: device, at: lensStop)
    self.lensCapabilities = lensCapabilities
    return lensCapabilities
  }

  /// Focuses and meters on a point in the device's normalized coordinate
  /// space, where (0, 0) is the sensor's top-left in landscape orientation.
  func focusAndExpose(at devicePoint: CGPoint) {
    focusAndExpose(at: devicePoint, isUserInitiated: true)
  }

  /// Captures at the preferred size of the camera connected right now, so a
  /// lens switch just before the shutter can't request a size the new camera
  /// lacks.
  func capturePhoto(preference: ResolutionPreference) async throws -> CapturedPhoto {
    guard let lensCapabilities else {
      throw CaptureError.notConfigured
    }

    let settings = makePhotoSettings(
      format: lensCapabilities.format,
      resolution: preference.resolution(in: lensCapabilities.resolutions)
    )

    if
      let captureRotationCoordinator,
      let connection = photoOutput.connection(with: .video)
    {
      // Portrait UI or not, the photo records how the phone was held.
      let angle = captureRotationCoordinator.videoRotationAngleForHorizonLevelCapture
      if connection.isVideoRotationAngleSupported(angle) {
        connection.videoRotationAngle = angle
      }
    }

    let uniqueID = settings.uniqueID
    defer {
      inFlightProcessors[uniqueID] = nil
    }
    return try await withCheckedThrowingContinuation { continuation in
      let processor = PhotoCaptureProcessor(
        format: lensCapabilities.format,
        continuation: continuation
      )
      inFlightProcessors[uniqueID] = processor
      photoOutput.capturePhoto(with: settings, delegate: processor)
    }
  }

  // MARK: - Private

  private var proRAWPixelFormat: OSType? {
    photoOutput.availableRawPhotoPixelFormatTypes.first {
      AVCapturePhotoOutput.isAppleProRAWPixelFormat($0)
    }
  }

  /// Applies everything that belongs to the connected camera. ProRAW support
  /// and the largest photo size come from the camera's format, so this runs
  /// whenever the camera changes.
  private func prepareForCapture(with device: AVCaptureDevice) {
    photoOutput.isAppleProRAWEnabled = photoOutput.isAppleProRAWSupported

    let resolutions = PhotoResolution.captureResolutions(
      fromSupportedMaxPhotoDimensions: device.activeFormat.supportedMaxPhotoDimensions
    )
    if let largest = resolutions.last {
      photoOutput.maxPhotoDimensions = largest.dimensions
    }
    photoOutput.maxPhotoQualityPrioritization = .quality
    // Lets the next capture start while the previous RAW is still processing.
    photoOutput.isResponsiveCaptureEnabled = photoOutput.isResponsiveCaptureSupported

    captureRotationCoordinator = AVCaptureDevice.RotationCoordinator(
      device: device,
      previewLayer: nil
    )
    observeSubjectAreaChanges(of: device)
  }

  private func makeLensCapabilities(
    for device: AVCaptureDevice,
    at lensStop: LensStop
  ) -> LensCapabilities {
    let resolutions = PhotoResolution.captureResolutions(
      fromSupportedMaxPhotoDimensions: device.activeFormat.supportedMaxPhotoDimensions
    )
    return LensCapabilities(
      format: proRAWPixelFormat != nil ? .proRAW : .heif,
      // A crop only covers the standard size's sensor area; AVFoundation
      // would upscale it to reach a larger size.
      resolutions: lensStop.isCrop ? Array(resolutions.prefix(1)) : resolutions
    )
  }

  private func makePhotoSettings(
    format: CaptureFormat,
    resolution: PhotoResolution?
  ) -> AVCapturePhotoSettings {

    let settings: AVCapturePhotoSettings
    switch format {
    case .proRAW:
      // Only reported for a camera that has this pixel format.
      settings = AVCapturePhotoSettings(rawPixelFormatType: proRAWPixelFormat!)
    case .heif:
      if photoOutput.availablePhotoCodecTypes.contains(.hevc) {
        settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
      } else {
        settings = AVCapturePhotoSettings()
      }
    }

    if let resolution {
      settings.maxPhotoDimensions = resolution.dimensions
    }
    settings.photoQualityPrioritization = .quality

    switch format {
    case .proRAW:
      // Photos and most viewers show a DNG through its embedded preview, so
      // it must be full size, like the Camera app's. The system clamps it to
      // the photo's actual size.
      if let thumbnailCodec = settings.availableRawEmbeddedThumbnailPhotoCodecTypes.first {
        settings.rawEmbeddedThumbnailPhotoFormat = [
          AVVideoCodecKey: thumbnailCodec,
          AVVideoWidthKey: settings.maxPhotoDimensions.width,
          AVVideoHeightKey: settings.maxPhotoDimensions.height,
        ]
      }
    case .heif:
      break
    }

    if let previewPixelFormat = settings.availablePreviewPhotoPixelFormatTypes.first {
      settings.previewPhotoFormat = [
        kCVPixelBufferPixelFormatTypeKey as String: previewPixelFormat,
        kCVPixelBufferWidthKey as String: Self.previewLongEdge,
        kCVPixelBufferHeightKey as String: Self.previewLongEdge,
      ]
    }
    return settings
  }

  private func applyZoomFactor(_ zoomFactor: CGFloat, to device: AVCaptureDevice) {
    do {
      try device.lockForConfiguration()
      defer { device.unlockForConfiguration() }
      device.videoZoomFactor = min(
        max(zoomFactor, device.minAvailableVideoZoomFactor),
        device.maxAvailableVideoZoomFactor
      )
    } catch {
      logger.error("Could not change zoom: \(error.localizedDescription)")
    }
  }

  private func focusAndExpose(at devicePoint: CGPoint, isUserInitiated: Bool) {
    guard let device = cameraInput?.device else { return }
    do {
      try device.lockForConfiguration()
      defer { device.unlockForConfiguration() }

      // A tap locks focus and exposure on the subject; a scene change hands
      // control back to continuous metering.
      let focusMode: AVCaptureDevice.FocusMode =
        isUserInitiated ? .autoFocus : .continuousAutoFocus
      if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(focusMode) {
        device.focusPointOfInterest = devicePoint
        device.focusMode = focusMode
      }

      let exposureMode: AVCaptureDevice.ExposureMode =
        isUserInitiated ? .autoExpose : .continuousAutoExposure
      if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(exposureMode) {
        device.exposurePointOfInterest = devicePoint
        device.exposureMode = exposureMode
      }

      device.isSubjectAreaChangeMonitoringEnabled = isUserInitiated
    } catch {
      logger.error("Could not focus: \(error.localizedDescription)")
    }
  }

  private func observeSubjectAreaChanges(of device: AVCaptureDevice) {
    if let subjectAreaObserver {
      NotificationCenter.default.removeObserver(subjectAreaObserver)
    }
    subjectAreaObserver = NotificationCenter.default.addObserver(
      forName: AVCaptureDevice.subjectAreaDidChangeNotification,
      object: device,
      queue: nil
    ) { [weak self] _ in
      Task {
        await self?.focusAndExpose(at: CGPoint(x: 0.5, y: 0.5), isUserInitiated: false)
      }
    }
  }

  /// Finds the physical back cameras and their lens stops.
  ///
  /// The virtual multi-camera device is only read, never connected: its
  /// constituent cameras and switch-over factors place each physical camera
  /// on the system Camera app's zoom scale.
  private static func discoverBackCameras() -> (
    devices: [BackCamera: AVCaptureDevice],
    lensStops: [LensStop]
  ) {
    let virtualDeviceTypes: [AVCaptureDevice.DeviceType] = [
      .builtInTripleCamera,
      .builtInDualWideCamera,
      .builtInDualCamera,
    ]
    let virtualDevice = virtualDeviceTypes.lazy
      .compactMap { AVCaptureDevice.default($0, for: .video, position: .back) }
      .first

    let physicalDevices =
      virtualDevice?.constituentDevices
      ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        .map { [$0] }
      ?? []
    // Camera n takes over at switch-over factor n - 1.
    let takeOverVideoZoomFactors =
      [1] + (virtualDevice?.virtualDeviceSwitchOverVideoZoomFactors ?? []).map {
        CGFloat(truncating: $0)
      }

    var devices: [BackCamera: AVCaptureDevice] = [:]
    var cameras: [(camera: BackCamera, takeOverVideoZoomFactor: CGFloat)] = []
    for (device, takeOverVideoZoomFactor) in zip(physicalDevices, takeOverVideoZoomFactors) {
      guard let camera = BackCamera(deviceType: device.deviceType) else { continue }
      devices[camera] = device
      cameras.append((camera, takeOverVideoZoomFactor))
    }

    // A 48 MP-class main sensor is what makes the 2× crop a full 12 MP photo.
    let hasHighResolutionMainCamera =
      devices[.wide]?.formats.contains { format in
        format.supportedMaxPhotoDimensions.contains {
          PhotoResolution(width: $0.width, height: $0.height).megapixels >= 40
        }
      } ?? false

    let lensStops = LensStop.stops(
      cameras: cameras,
      displayZoomFactorMultiplier: virtualDevice?.displayVideoZoomFactorMultiplier ?? 1,
      offersMainCameraCrop: hasHighResolutionMainCamera
    )
    return (devices, lensStops)
  }

  /// Large enough for a crisp thumbnail on a 3× display.
  private static let previewLongEdge = 512
}

extension BackCamera {

  fileprivate init?(deviceType: AVCaptureDevice.DeviceType) {
    switch deviceType {
    case .builtInUltraWideCamera:
      self = .ultraWide
    case .builtInWideAngleCamera:
      self = .wide
    case .builtInTelephotoCamera:
      self = .telephoto
    default:
      return nil
    }
  }
}
