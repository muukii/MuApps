import ChatGPTPlanUI
import SwiftUI

@main
struct ChatGPTPlanDemoApp: App {
  private let session = ChatGPTPlanSession(
    appName: "ChatGPT Plan Demo", keychainService: "app.muukii.chatgptplandemo.chatgpt-plan"
  )

  var body: some Scene {
    WindowGroup {
      ContentView(session: session)
        #if os(macOS)
          .frame(minWidth: 520, minHeight: 440)
        #endif
    }
    #if os(macOS)
      .defaultSize(width: 620, height: 520)
    #endif
  }
}
