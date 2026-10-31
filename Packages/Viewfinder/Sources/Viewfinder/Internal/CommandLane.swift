import AVFoundation
import Synchronization

/// Everything the app has asked of the device, as one value. Written only on the main actor.
struct DeviceIntent: Sendable, Hashable {
  enum Focus: Sendable, Hashable {
    case continuous
    /// One-shot autofocus at a tapped point, monitoring the subject area.
    case point(DevicePoint)
    case locked(LensPosition)
  }

  enum WhiteBalance: Sendable, Hashable {
    case automatic
    case locked(Kelvin, Tint)
  }

  /// The position to start on while `lensID` is nil or names a lens the device doesn't have.
  var position: CameraPosition
  var lensID: CameraLens.ID?
  /// `nil` is the selected lens's own stop.
  var zoom: ZoomFactor?
  var exposure: ExposureProgram
  var bias: ExposureBias
  var focus: Focus
  /// Counts focus taps, so a second tap at the same point still refocuses.
  var focusTap: Int
  var whiteBalance: WhiteBalance

  init(position: CameraPosition) {
    self.position = position
    self.lensID = nil
    self.zoom = nil
    self.exposure = .automatic
    self.bias = ExposureBias(0)
    self.focus = .continuous
    self.focusTap = 0
    self.whiteBalance = .automatic
  }
}

enum LaneCommand: Sendable {
  case start
  case stop
  /// Apply the latest intent. Many reconciles in a row cost one device write each at most, and
  /// writes for parameters whose intent didn't change are skipped, so values Camera Control set
  /// on the device survive until the app changes that same parameter.
  case reconcile
  case capturePhoto(PhotoRequest)
}

/// The options for one press, built on the main actor at press time from the facts of the camera
/// connected then. The engine resolves `flash` and `resolution` again against the camera
/// connected when the press reaches the photo output, which a queued lens switch may have changed.
struct PhotoShot: Sendable, Hashable {
  /// What the device delivers: ProRAW, or the fallback.
  var format: PhotoFormat
  var flash: FlashMode
  var resolution: ResolutionPreference
  /// `resolution` against the lens the press saw. `nil` when the lens reports no sizes.
  var dimensions: PhotoResolution?
  var isMirrored: Bool
  /// The program the device is under at the press, which decides whether the photo may override
  /// the device's ISO and exposure duration.
  var exposure: ExposureProgram
}

/// One press's settings, made and tracked on the main actor, then handed to the session queue.
///
/// `@unchecked Sendable` is this type's one invariant: the main actor never touches `settings`
/// after `startTrackingCaptureRequest(using:)` returns, and the session queue only reads it, to
/// clone the settings it hands the photo output.
final class PhotoRequest: @unchecked Sendable {
  let settings: AVCapturePhotoSettings
  let shot: PhotoShot

  init(settings: AVCapturePhotoSettings, shot: PhotoShot) {
    self.settings = settings
    self.shot = shot
  }

  var uniqueID: Int64 {
    settings.uniqueID
  }
}

/// The one FIFO from the main actor to the session queue.
///
/// `send` is synchronous on the main actor, so lane order is call order. The latest intent sits
/// in a lock-protected box beside the stream; a `.reconcile` reads it when processed, which is
/// what coalesces a 120 Hz slider drag into whatever the device can take.
@MainActor
final class CommandLane {
  let commands: AsyncStream<LaneCommand>
  let intentBox: IntentBox
  private let continuation: AsyncStream<LaneCommand>.Continuation

  init(intent: DeviceIntent) {
    let (commands, continuation) = AsyncStream<LaneCommand>.makeStream(bufferingPolicy: .unbounded)
    self.commands = commands
    self.continuation = continuation
    self.intentBox = IntentBox(intent)
  }

  /// Ends the engine's drain loop once the camera is gone, after the commands already queued.
  deinit {
    continuation.finish()
  }

  func send(_ command: LaneCommand) {
    continuation.yield(command)
  }

  func updateIntent(_ update: (inout DeviceIntent) -> Void) {
    intentBox.update(update)
    send(.reconcile)
  }

  /// Writes an intent the device already has (Camera Control changed it on the session queue),
  /// so no reconcile follows.
  func adoptIntent(_ update: (inout DeviceIntent) -> Void) {
    intentBox.update(update)
  }
}

/// The latest intent, readable from the session queue when a `.reconcile` is processed.
final class IntentBox: Sendable {
  private let storage: Mutex<DeviceIntent>

  init(_ intent: DeviceIntent) {
    storage = Mutex(intent)
  }

  var value: DeviceIntent {
    storage.withLock { $0 }
  }

  func update(_ update: (inout DeviceIntent) -> Void) {
    storage.withLock { update(&$0) }
  }
}
