import ChatGPTPlan
import Containerization
import MuAppRuntime
import SwiftData
import SwiftUI
import TipKit
import VerseLibrary

@main
struct YouTubeSubtitleApp: App {

  @Environment(\.scenePhase) private var scenePhase
  #if os(iOS)
    @UIApplicationDelegateAdaptor(VerseAppDelegate.self) private var appDelegate
  #else
    @NSApplicationDelegateAdaptor(VerseAppDelegate.self) private var appDelegate
  #endif

  private let runtime = AppRuntime<VerseAppServices>()

  init() {
    _ = AudioSessionManager.shared
  }

  var body: some Scene {
    WindowGroup {
      runtime.root { services in
        ContentView()
          #if os(macOS)
            .environment(services.commands)
            .frame(minWidth: 480, minHeight: 600)
          #endif
          .modelContainer(services.library.modelContainer)
          .environment(services.downloads)
          .environment(services.transcription)
          .environment(services.history)
          .environment(services.library)
          .environment(services.library.sessions)
          .environment(\.verseChatGPT, services.chatGPT)
          .task {
            appDelegate.library = services.library
            appDelegate.registerForRemoteNotifications()
            try? Tips.configure([.displayFrequency(.immediate)])
          }
          .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await services.library.refresh() } }
          }
      } failure: { error in
        startupFailure(error)
      }
    }
    .defaultSize(width: 900, height: 760)
    .commands {
      LibraryCommands()
      PlayerCommands(defaults: runtime.defaults)
    }

    #if os(macOS)
      SwiftUI.Settings {
        runtime.root { services in
          SettingsView()
            .environment(services.commands)
            .frame(width: 520, height: 560)
            .modelContainer(services.library.modelContainer)
            .environment(services.downloads)
            .environment(services.transcription)
            .environment(services.history)
            .environment(services.library)
            .environment(services.library.sessions)
        } failure: { error in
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
final class VerseAppServices: AppInstance {
  let context: AppContext
  let library: VerseLibraryRuntime
  let downloads: DownloadManager
  let transcription = TranscriptionService()
  let history: VideoItemService
  let chatGPT = VerseChatGPTSession()
  #if os(macOS)
  let commands: VerseCommandInbox
  #endif
  private var startup: Task<Void, Never>?

  init(context: AppContext) throws {
    self.context = context
    let testing = NSClassFromString("XCTestCase") != nil
    let environment =
      Bundle.main.object(forInfoDictionaryKey: "VerseCloudKitEnvironment") as? String
      ?? "Development"
    let root = context.directory
      .appendingPathComponent(testing ? "Tests" : environment, isDirectory: true)
    library = try VerseLibraryRuntime(rootURL: root, inMemory: testing, syncEnabled: !testing)
    #if os(macOS)
    commands = VerseCommandInbox(library: library, directory: root)
    #endif
    downloads = DownloadManager(
      modelContainer: library.modelContainer,
      directory: root.appending(path: "Downloads")
    )
    history = VideoItemService(content: library.content, downloadManager: downloads)
  }

  func start() async {
    startup = Task { [weak self, downloads, library] in
      await downloads.restorePendingDownloads()
      guard !Task.isCancelled else { return }
      await library.refresh()
      #if os(macOS)
      if !Task.isCancelled { self?.commands.restore() }
      #endif
    }
  }

  func shutdown() async {
    startup?.cancel()
    #if os(macOS)
    await commands.shutdown()
    #endif
    await transcription.shutdown()
    await downloads.shutdown()
    await library.shutdown()
    await startup?.value
    startup = nil
  }
}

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
