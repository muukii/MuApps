import VerseLibrary

#if os(iOS)
  import UIKit

  @MainActor
  final class VerseAppDelegate: NSObject, UIApplicationDelegate {
    weak var library: VerseLibraryRuntime?

    func registerForRemoteNotifications() {
      UIApplication.shared.registerForRemoteNotifications()
    }

    func application(
      _ application: UIApplication,
      didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
      guard let library else {
        return .noData
      }
      await library.refresh()
      return library.lastRefreshError == nil ? .newData : .failed
    }
  }
#else
  import AppKit

  @MainActor
  final class VerseAppDelegate: NSObject, NSApplicationDelegate {
    weak var library: VerseLibraryRuntime?

    func registerForRemoteNotifications() {
      NSApplication.shared.registerForRemoteNotifications()
    }

    func application(
      _ application: NSApplication,
      didReceiveRemoteNotification userInfo: [String: Any]
    ) {
      Task { await library?.refresh() }
    }
  }
#endif
