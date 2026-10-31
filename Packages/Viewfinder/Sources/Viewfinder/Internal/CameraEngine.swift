import AVFoundation

/// The session side. Owns the session, the devices, the outputs, both rotation coordinators,
/// the readiness coordinator, in-flight photo delegates keyed by `uniqueID`, Camera Control
/// controls and their delegate, and the interruption and runtime-error observers.
@CaptureActor
final class CameraEngine: CameraBackend {
  private let configuration: EngineConfiguration
  private let intentBox: IntentBox
  private let events: AsyncStream<EngineEvent>.Continuation
  private weak var camera: Camera?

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

  /// Drains the lane in order until the stream ends.
  func drain(_ commands: AsyncStream<LaneCommand>) async {
    for await command in commands {
      switch command {
      case .start:
        events.yield(.status(.unavailable(.configurationFailed("The hardware engine is not implemented yet."))))
      case .stop, .reconcile:
        break
      case .capturePhoto(let request):
        Task { @MainActor [camera] in
          camera?.captureCouldNotStart(uniqueID: request.uniqueID, message: "The camera is not running.")
        }
      }
    }
  }
}
