import MuAppRuntime
import SwiftUI

@main
struct VoiceRecorderApp: App {
  private let runtime = AppRuntime { VoiceRecorderViewModel() }
  @Environment(\.scenePhase) private var scenePhase

  var body: some Scene {
    WindowGroup {
      runtime.root { viewModel in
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
