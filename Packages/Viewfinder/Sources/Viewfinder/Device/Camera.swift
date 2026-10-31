import Foundation
import Observation
import SwiftUI

/// The device layer: a photo camera as an observable value store. State to read, intents to
/// write, and one method for the one thing that isn't state, pressing the shutter from code.
///
/// Create one in `@State` (its initializer has no side effects; discovery and configuration
/// wait for a `.camera(_:)` scope). Every capture is a `Photo`, so the camera is not generic and
/// the scope can put it in the environment, where any view below reads it with
/// `@Environment(Camera.self)`.
///
/// Every write is an intent. The camera reflects it at once, and one ordered lane carries it to
/// the session queue, which applies the difference to the device. Intents and shutter presses
/// enter the lane synchronously on the main actor, so they reach the device in the order the
/// person made them: a lens tapped just before the shutter is honored, and a focus tap lands
/// before the next capture.
@MainActor
@Observable
public final class Camera {

  // MARK: State

  /// Starts as `.accessDenied` when access is already denied (read synchronously at init, which
  /// shows no UI), so a denied screen never flashes an empty preview first.
  public private(set) var status: CameraStatus
  /// The positions this device has. Empty until the first scope discovers devices.
  public private(set) var availablePositions: [CameraPosition]
  /// The lenses at the current position, in zoom order. Empty until discovery.
  public private(set) var lenses: [CameraLens]
  public private(set) var shutter: ShutterState
  public private(set) var hardwareControlsAppearance: HardwareControlsAppearance
  /// A failure that didn't end the session. Set it to nil to dismiss.
  public var failure: CameraFailure?

  // MARK: Intents

  /// The selected position. Setting it selects that position's default lens. On macOS, and
  /// whenever the requested position doesn't exist, the camera uses `.unspecified`.
  public var position: CameraPosition {
    get { fatalError("not implemented") }
    set { fatalError("not implemented") }
  }

  public var canFlip: Bool {
    availablePositions.contains(.front) && availablePositions.contains(.back)
  }

  /// The selected lens, `nil` until discovery. It changes at once; the input swap follows on the
  /// session queue, and the preview keeps its rotation across the swap.
  public var lens: CameraLens? {
    get { fatalError("not implemented") }
    set { fatalError("not implemented") }
  }

  /// Resolution and flash to write; format and resolutions to read. Only the settable fields are
  /// read on write.
  public var photo: PhotoState {
    get { fatalError("not implemented") }
    set { fatalError("not implemented") }
  }


  public var exposure: ExposureControls {
    get { fatalError("not implemented") }
    set {
      // TODO: diff `newValue` against the current snapshot:
      //   - toggles or targets changed -> intent.exposure = newValue.program (clamped to range)
      //   - bias changed and availability == .adjustable -> intent.bias = newValue.bias.value
      //   then lane.send(.reconcile). Camera-owned fields (range, reading) are ignored.
      fatalError("not implemented")
    }
  }

  public var whiteBalance: WhiteBalanceControls {
    get { fatalError("not implemented") }
    set { fatalError("not implemented") }
  }

  /// Automatic is continuous autofocus. A target locks focus at that lens position.
  public var focus: ManualControl<LensPosition> {
    get { fatalError("not implemented") }
    set { fatalError("not implemented") }
  }

  /// On the Camera app's scale. Never automatic.
  public var zoom: ManualControl<ZoomFactor> {
    get { fatalError("not implemented") }
    set { fatalError("not implemented") }
  }

  /// Where a tap asked the camera to focus and expose. Setting it runs a one-shot autofocus and
  /// auto exposure at that point with subject-area monitoring on. When the subject area changes
  /// the camera returns to continuous autofocus and exposure at the center and sets this back to
  /// `nil`, so a focus indicator drawn from it disappears at exactly the right moment.
  public var focusPoint: DevicePoint? {
    get { fatalError("not implemented") }
    set { fatalError("not implemented") }
  }

  // MARK: Actions

  /// Takes a photo from code when the shutter is ready: a self-timer, an App Intent, a keyboard
  /// shortcut. VoiceOver's action on `Shutter` is this same press. It is ignored while another
  /// source holds the shutter.
  public func activateShutter() {
    receive(.activate)
  }

  // MARK: Initialization

  /// The camera a screen will use. Nothing runs until a `.camera(_:)` scope starts it.
  public init(
    photo: PhotoOptions = .heif,
    position: CameraPosition = .back,
    lenses: LensSelection = .wide,
    mirroring: Mirroring = .matchesPreview,
    hardwareControls: [HardwareControl] = [],
    source: CameraSource = .automatic
  ) {
    fatalError("not implemented")
  }

  // MARK: Internals

  /// Set by the scope. Hardware and on-screen presses both honor it.
  @ObservationIgnored var allowsCapture: Bool = true
  /// The newest delivery closure from the scope, `nil` for a preview-only scope. A photo that
  /// began always delivers here, even after the scope disappeared: the in-flight work retains
  /// the camera.
  @ObservationIgnored var deliver: (@MainActor (Photo) async -> Void)?

  /// Runs the camera until the calling task is cancelled, then stops it. Only the scope calls
  /// this. A second scope's run waits for the first one's teardown in the lane, so a quick
  /// dismiss and re-present converges on a running session instead of racing start against stop.
  func run() async {
    // TODO:
    //   status = authorization
    //   lane.send(.start)          // discover, configure, startRunning, reconcile(full)
    //   await withTaskCancellationHandler(until cancelled) { ... } onCancel: { lane.send(.stop) }
    //   .stop: first wait for every in-flight photo delegate (didFinishCaptureFor), so a photo
    //          that began still delivers; then stopRunning, status = .available(.stopped)
    fatalError("not implemented")
  }
}

extension Camera {
  var respondsToHardwareButtons: Bool {
    // TODO: shutter.phase != .unavailable
    fatalError("not implemented")
  }

  var previewSource: PreviewSource {
    fatalError("not implemented")
  }

  func receive(_ input: ShutterInput) {
    // TODO:
    //   var machine = self.machineState
    //   guard let effect = ShutterMachine.reduce(&machine, input, context) else { commit machine; return }
    //   switch effect {
    //   case .capturePhoto:
    //     // On the main actor, before any hop: build the settings, then
    //     // readinessCoordinator.startTrackingCaptureRequest(using: settings), which flips
    //     // readiness synchronously so a queued touch can't fire a second capture.
    //     lane.send(.capturePhoto(shot, settingsTransfer))
    //   }
    fatalError("not implemented")
  }
}
