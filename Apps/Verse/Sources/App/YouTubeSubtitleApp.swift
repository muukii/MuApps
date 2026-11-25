import SwiftData
import SwiftUI
import TipKit
import VerseLibrary
#if os(macOS) && DEBUG
import ChatGPTPlan
#endif

@main
struct YouTubeSubtitleApp: App {

  @Environment(\.scenePhase) private var scenePhase
  #if os(iOS)
    @UIApplicationDelegateAdaptor(VerseAppDelegate.self) private var appDelegate
  #else
    @NSApplicationDelegateAdaptor(VerseAppDelegate.self) private var appDelegate
  #endif

  private let startup: Result<VerseAppServices, any Error>

  init() {
    _ = AudioSessionManager.shared
    startup = Result { try VerseAppServices() }
  }

  var body: some Scene {
    WindowGroup {
      switch startup {
      case .success(let services):
        ContentView()
          #if os(macOS)
            .frame(minWidth: 480, minHeight: 600)
          #endif
          .modelContainer(services.library.modelContainer)
          .environment(services.downloads)
          .environment(services.history)
          .environment(services.library)
          .environment(services.library.sessions)
          #if os(macOS) && DEBUG
            .environment(\.verseChatGPT, services.chatGPT)
          #endif
          .task {
            appDelegate.library = services.library
            appDelegate.registerForRemoteNotifications()
            try? Tips.configure([.displayFrequency(.immediate)])
            await services.start()
          }
          .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await services.library.refresh() } }
          }
      case .failure(let error):
        startupFailure(error)
      }
    }
    .defaultSize(width: 900, height: 760)
    .commands {
      LibraryCommands()
      PlayerCommands()
    }

    #if os(macOS)
      SwiftUI.Settings {
        switch startup {
        case .success(let services):
          SettingsView()
            .frame(width: 520, height: 560)
            .modelContainer(services.library.modelContainer)
            .environment(services.downloads)
            .environment(services.history)
            .environment(services.library)
            .environment(services.library.sessions)
        case .failure(let error):
          startupFailure(error)
        }
      }
    #endif
  }

  private func startupFailure(_ error: any Error) -> some View {
    ContentUnavailableView {
      Label("Library Unavailable", systemImage: "externaldrive.badge.exclamationmark")
    } description: {
      Text("Verse could not open its library. No data was deleted.\n\(error.localizedDescription)")
    }
  }
}

@MainActor
private final class VerseAppServices {
  let library: VerseLibraryRuntime
  let downloads: DownloadManager
  let history: VideoItemService
  #if os(macOS) && DEBUG
  let chatGPT = VerseChatGPTSession()
  #endif
  private var hasStarted = false

  init() throws {
    let testing = NSClassFromString("XCTestCase") != nil
    let environment =
      Bundle.main.object(forInfoDictionaryKey: "VerseCloudKitEnvironment") as? String
      ?? "Development"
    let root = URL.applicationSupportDirectory
      .appendingPathComponent("VerseLibrary-v1", isDirectory: true)
      .appendingPathComponent(testing ? "Tests" : environment, isDirectory: true)
    library = try VerseLibraryRuntime(rootURL: root, inMemory: testing, syncEnabled: !testing)
    downloads = DownloadManager(modelContainer: library.modelContainer)
    history = VideoItemService(content: library.content, downloadManager: downloads)
  }

  func start() async {
    guard !hasStarted else {
      return
    }
    hasStarted = true
    await downloads.restorePendingDownloads()
    await library.refresh()
  }
}

#if os(macOS) && DEBUG
extension EnvironmentValues {
  @Entry var verseChatGPT: VerseChatGPTSession?
}

@MainActor
final class VerseChatGPTSession {

  private var session: ChatGPTAccountSession?

  func accountSession() throws -> ChatGPTAccountSession {
    if let session { return session }
    let session = try ChatGPTAccountSession(
      appName: "Verse", keychainService: "app.muukii.verse.chatgpt-plan"
    )
    self.session = session
    return session
  }

}
#endif
