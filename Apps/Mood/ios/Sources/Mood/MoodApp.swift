import Containerization
import FargCamera
import MuAppRuntime
import SwiftUI

@main
struct MoodApp: App {
  private let runtime = AppRuntime<MoodServices>()

  var body: some Scene {
    WindowGroup {
      runtime.root { services in
        CameraCaptureView(bundledLooksIn: .main, defaults: services.context.defaults)
      }
    }
  }
}

private final class MoodServices: AppInstance {
  let context: AppContext

  init(context: AppContext) {
    self.context = context
  }
}
