import Dispatch

/// The capture session's serial queue as a global actor. Internal: with photos only, no app code
/// runs on the session queue.
///
/// Every AVFoundation object the library owns lives here: the session, devices, outputs,
/// rotation coordinators, and Camera Control sliders. Control actions run on this same queue,
/// which `AVCaptureSlider` requires ("the same exclusive execution context"). The compiler
/// rejects AVFoundation access from the wrong queue, which is the bug Journal's
/// `@unchecked Sendable` session had.
@globalActor
actor CaptureActor {
  static let shared = CaptureActor()

  nonisolated let queue = DispatchSerialQueue(label: "viewfinder.capture-session")

  nonisolated var unownedExecutor: UnownedSerialExecutor {
    queue.asUnownedSerialExecutor()
  }
}
