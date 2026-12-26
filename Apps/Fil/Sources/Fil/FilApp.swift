import AVFoundation
import Camera
import MuAppRuntime
import SwiftUI

@main
struct FilApp: App {
  private let runtime = AppRuntime<FilServices>()

  var body: some Scene {
    WindowGroup {
      runtime.root { services in
        CameraScreen(source: services.source)
      }
    }
  }
}

@MainActor
private final class FilServices: AppInstance {
  let context: AppContext
  let source: CameraSource?

  init(context: AppContext) {
    self.context = context
    source = Self.cameraSource()
  }

  // Avoid a permission prompt when no back camera exists, including Simulator.
  private static func cameraSource() -> CameraSource? {
    #if DEBUG && targetEnvironment(simulator)
    if ProcessInfo.processInfo.arguments.contains("-FilSimulatedCamera") {
      return .simulated(.init())
    }
    #endif
    guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
    else { return nil }
    return .hardware
  }
}
