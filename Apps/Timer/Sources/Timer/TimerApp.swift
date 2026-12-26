import SwiftUI
import UIKit
import UserNotifications

@main
struct TimerApp: App {

  @UIApplicationDelegateAdaptor(NotificationDelegate.self) private var delegate

  var body: some Scene {
    WindowGroup {
      TimerScreen()
        .preferredColorScheme(.dark)
    }
  }

}

private final class NotificationDelegate: NSObject, UIApplicationDelegate,
  UNUserNotificationCenterDelegate
{

  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return true
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    [.banner, .sound]
  }

}
