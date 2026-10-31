import Foundation

/// One camera implementation behind the lane, chosen once from `CameraSource`.
enum BackendKind: Sendable, Hashable {
  case hardware
  case simulated(CameraSimulation)

  static func select(_ source: CameraSource) -> BackendKind {
    switch source {
    case .hardware: .hardware
    case .simulated(let simulation): .simulated(simulation)
    case .automatic: runsWithoutHardware ? .simulated(CameraSimulation()) : .hardware
    }
  }

  /// The Simulator and Xcode previews, where no capture device exists.
  static var runsWithoutHardware: Bool {
    #if targetEnvironment(simulator)
    true
    #else
    ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    #endif
  }

  /// Only hardware needs the person's permission.
  var needsAuthorization: Bool {
    switch self {
    case .hardware: true
    case .simulated: false
    }
  }
}

/// What every backend gets from the camera's initializer.
struct EngineConfiguration: Sendable {
  let photo: PhotoOptions
  let lensSelection: LensSelection
  let mirroring: Mirroring
  let hardwareControls: [HardwareControl]
}

/// A backend drains the lane in order until the stream ends, then releases every device. Its
/// initializer runs on the main actor and must store only values; devices are created on the
/// session queue at `.start`.
@CaptureActor
protocol CameraBackend: AnyObject, Sendable {
  func drain(_ commands: AsyncStream<LaneCommand>) async
}
