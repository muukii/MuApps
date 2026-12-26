import AVFoundation
import Camera
import MuAppRuntime
import SwiftUI

@main
struct FilApp: App {
  // Avoid a permission prompt when no back camera exists, including Simulator.
  private let runtime = AppRuntime<CameraSource?> {
    #if DEBUG && targetEnvironment(simulator)
    if ProcessInfo.processInfo.arguments.contains("-FilSimulatedCamera") {
      return .simulated(.init())
    }
    #endif
    guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
    else { return nil }
    return .hardware
  }

  var body: some Scene {
    WindowGroup {
      runtime.root { source in
        CameraScreen(source: source)
      }
    }
  }
}
