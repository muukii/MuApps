import MuAppRuntime
import SwiftUI

@main
struct VoiceRecorderApp: App {
  private let runtime = AppRuntime<VoiceRecorderServices>()
  @Environment(\.scenePhase) private var scenePhase

  var body: some Scene {
    WindowGroup {
      runtime.root { services in
        let viewModel = services.viewModel
        ContentView(viewModel: viewModel)
          .onChange(of: scenePhase) { _, phase in
            if phase == .background {
              viewModel.stopAll()
            }
          }
      }
    }
  }
}

@MainActor
private final class VoiceRecorderServices: AppInstance {
  let context: AppContext
  let viewModel = VoiceRecorderViewModel()

  init(context: AppContext) {
    self.context = context
  }

  func shutdown() async {
    await viewModel.shutdown()
  }
}
