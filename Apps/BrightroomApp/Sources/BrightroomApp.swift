import MuAppRuntime
import SwiftUI

@main
struct BrightroomApp: App {

  private let runtime = AppRuntime { ImageDocumentLoader() }

  var body: some Scene {
    WindowGroup {
      runtime.root { loader in
        ContentView(loader: loader)
      }
    }
    .defaultSize(width: 1200, height: 800)
  }
}
