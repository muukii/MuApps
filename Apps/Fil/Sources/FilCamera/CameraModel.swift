@preconcurrency import AVFoundation
import Observation

/// The capture screen's state and actions, bridging the capture engine to
/// SwiftUI.
@MainActor
@Observable
public final class CameraModel {

  public enum Status: Hashable, Sendable {
    /// Resolving permissions and configuring the camera.
    case preparing
    case running
    case cameraAccessDenied
    /// No camera exists, as on the Simulator, or it could not be configured.
    case cameraUnavailable
  }

  /// How the shutter presents itself and whether it accepts a press.
  public enum ShutterState: Hashable, Sendable {
    case ready
    /// Briefly unavailable between rapid presses. Apple advises against
    /// dimming for this, because it flickers.
    case momentarilyBusy
    /// A long exposure is still gathering frames.
    case waitingForCapture
    /// Earlier photos are still processing.
    case processing
    case unavailable
  }

  public enum PhotoLibraryAccess: Hashable, Sendable {
    case undetermined
    case authorized
    case denied
  }

  public private(set) var status: Status = .preparing
  /// The connected camera's format.
  public private(set) var format: CaptureFormat?
  /// The sizes the selected lens stop offers, in ascending order.
  public private(set) var availableResolutions: [PhotoResolution] = []
  /// Like the system Camera app's ProRAW Max, capture at full size by default.
  public private(set) var resolutionPreference: ResolutionPreference = .full
  public private(set) var activeLensStop: LensStop?
  public private(set) var shutterState: ShutterState = .unavailable
  public private(set) var photoLibraryAccess: PhotoLibraryAccess = .undetermined
  public private(set) var sessionPhotos: [SessionPhoto] = []
  public private(set) var lastErrorMessage: String?

  /// The camera the session is connected to. It trails `activeLensStop`
  /// until a switch finishes, which is when the preview must re-derive its
  /// rotation.
  private(set) var connectedCamera: BackCamera?

  public var lensStops: [LensStop] {
    captureService.lensStops
  }

  public var selectedResolution: PhotoResolution? {
    resolutionPreference.resolution(in: availableResolutions)
  }

  /// Whether a shutter press right now would capture a photo.
  public var canCapture: Bool {
    guard case .running = status, case .authorized = photoLibraryAccess else {
      return false
    }
    switch shutterState {
    case .ready:
      return true
    case .momentarilyBusy, .waitingForCapture, .processing, .unavailable:
      return false
    }
  }

  let captureService = CaptureService()

  @ObservationIgnored private var readinessMonitor: CaptureReadinessMonitor?
  @ObservationIgnored private var isStarting = false
  /// Device changes run in the order people make them, and a capture waits
  /// for the ones already requested, such as a lens switch just before it.
  @ObservationIgnored private var deviceChangeTask: Task<Void, Never>?

  public init() {}

  /// Resolves permissions, configures the camera on first use, and starts
  /// the preview. Call it again when the app returns to the foreground so
  /// access granted in Settings takes effect.
  public func start() async {
    guard !isStarting else { return }
    isStarting = true
    defer { isStarting = false }

    if connectedCamera == nil {
      guard let initialLensStop = captureService.initialLensStop else {
        status = .cameraUnavailable
        return
      }
      guard await Self.requestCameraAccess() else {
        status = .cameraAccessDenied
        return
      }

      let readinessMonitor = CaptureReadinessMonitor { [weak self] readiness in
        self?.shutterState = ShutterState(readiness)
      }
      self.readinessMonitor = readinessMonitor

      do {
        let lensCapabilities = try await captureService.configure(
          at: initialLensStop,
          readinessMonitor: readinessMonitor
        )
        activeLensStop = initialLensStop
        apply(lensCapabilities, connectedTo: initialLensStop)
      } catch {
        status = .cameraUnavailable
        lastErrorMessage = error.localizedDescription
        return
      }
    }

    switch photoLibraryAccess {
    case .undetermined, .denied:
      photoLibraryAccess = await PhotoLibrary.requestAddAccess() ? .authorized : .denied
    case .authorized:
      break
    }

    await captureService.startRunning()
    // The session owns the camera's format while running, and another app
    // may have used the camera in the meantime, so re-apply the selected lens.
    if let activeLensStop {
      select(activeLensStop)
    }
    status = .running
  }

  public func select(_ lensStop: LensStop) {
    activeLensStop = lensStop
    enqueueDeviceChange { [weak self, captureService] in
      do {
        let lensCapabilities = try await captureService.select(lensStop)
        self?.apply(lensCapabilities, connectedTo: lensStop)
      } catch {
        self?.lastErrorMessage = error.localizedDescription
      }
    }
  }

  /// Chooses between the standard size and the full size. The preference
  /// carries over to other lenses, which may only offer the standard size.
  public func select(_ resolution: PhotoResolution) {
    resolutionPreference = resolution == availableResolutions.first ? .standard : .full
  }

  /// Focuses and meters on a point in the device's normalized coordinate
  /// space, as `CameraPreview` reports it.
  public func focusAndExpose(at devicePoint: CGPoint) {
    enqueueDeviceChange { [captureService] in
      await captureService.focusAndExpose(at: devicePoint)
    }
  }

  public func capturePhoto() {
    guard canCapture else { return }

    let preference = resolutionPreference
    let pendingDeviceChange = deviceChangeTask
    // Deliberately unstructured: once the shutter fires, the photo is
    // captured and saved even if the capture screen goes away.
    Task { [weak self, captureService] in
      await pendingDeviceChange?.value
      do {
        let photo = try await captureService.capturePhoto(preference: preference)
        let saved = try await PhotoLibrary.save(photo)
        if let saved, let self {
          sessionPhotos.insert(saved, at: 0)
          if sessionPhotos.count > 20 { sessionPhotos.removeLast() }
        }
        self?.lastErrorMessage = nil
      } catch {
        self?.lastErrorMessage = error.localizedDescription
      }
    }
  }

  private func apply(_ lensCapabilities: LensCapabilities, connectedTo lensStop: LensStop) {
    format = lensCapabilities.format
    availableResolutions = lensCapabilities.resolutions
    connectedCamera = lensStop.camera
  }

  private func enqueueDeviceChange(_ change: @escaping @MainActor @Sendable () async -> Void) {
    let previousChange = deviceChangeTask
    deviceChangeTask = Task {
      await previousChange?.value
      await change()
    }
  }

  private static func requestCameraAccess() async -> Bool {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .authorized:
      return true
    case .notDetermined:
      return await AVCaptureDevice.requestAccess(for: .video)
    case .denied, .restricted:
      return false
    @unknown default:
      return false
    }
  }
}

extension CameraModel.ShutterState {

  fileprivate init(_ readiness: AVCapturePhotoOutput.CaptureReadiness) {
    switch readiness {
    case .sessionNotRunning:
      self = .unavailable
    case .ready:
      self = .ready
    case .notReadyMomentarily:
      self = .momentarilyBusy
    case .notReadyWaitingForCapture:
      self = .waitingForCapture
    case .notReadyWaitingForProcessing:
      self = .processing
    @unknown default:
      self = .momentarilyBusy
    }
  }
}
