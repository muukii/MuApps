import CloudKit
import Foundation
import JournalVault
import OSLog
import Observation
import UserNotifications

#if canImport(UIKit)
  import UIKit
#elseif canImport(AppKit)
  import AppKit
#endif

/// App-scoped owner for Tinycurve's system-notification authorization and
/// foreground presentation policy.
///
/// This is intentionally separate from `JournalNotificationCenter`: that type
/// renders transient in-app feedback, while this controller owns only the
/// operating system's permission, APNs registration, and direct CloudKit Pulse
/// notification presentation. It never creates local notifications or sends a
/// device token to an app-operated server.
@MainActor
@Observable
final class SystemNotificationAuthorization: NSObject, UNUserNotificationCenterDelegate {

  /// The current user-visible system-notification capability.
  ///
  /// `unresolved` is used only while the controller has not read the system
  /// settings. `enabled` preserves both delivery style and the individual
  /// alert/sound settings so Settings can explain a partially enabled state.
  enum Status: Equatable, Sendable {
    case unresolved
    case notDetermined
    case denied
    case enabled(Delivery)

    /// Delivery mode granted by the system.
    enum Delivery: Equatable, Sendable {
      /// Notifications may be delivered immediately when the user's alert
      /// settings permit it.
      case immediate(alert: Bool, sound: Bool)

      /// The system accepts notifications but delivers them quietly.
      case quiet(alert: Bool, sound: Bool)

      /// Whether the user currently permits alert presentation.
      var isAlertEnabled: Bool {
        switch self {
        case .immediate(let alert, _), .quiet(let alert, _):
          alert
        }
      }

      /// Whether the user currently permits notification sound.
      var isSoundEnabled: Bool {
        switch self {
        case .immediate(_, let sound), .quiet(_, let sound):
          sound
        }
      }
    }
  }

  /// One shared controller is retained for the application's full lifetime.
  ///
  /// The app delegate obtains this instance before launch completes to install
  /// it as `UNUserNotificationCenter`'s delegate. SwiftUI receives the same
  /// instance explicitly through the environment.
  static let shared = SystemNotificationAuthorization()

  /// Last authorization state read from `UNUserNotificationCenter`.
  private(set) var status: Status = .unresolved

  @ObservationIgnored private let notificationCenter: UNUserNotificationCenter
  @ObservationIgnored
  private let notificationSettingsSnapshot:
    @MainActor () async -> SystemNotificationAuthorizationSnapshot
  @ObservationIgnored
  private let authorizationRequest: @MainActor () async throws -> Bool
  @ObservationIgnored private let remoteRegistration: @MainActor () -> Void
  @ObservationIgnored private var isAuthorizationRequestInFlight = false
  @ObservationIgnored private static let logger = Logger(
    subsystem: "app.muukii.journal",
    category: "SystemNotificationAuthorization"
  )

  /// Creates an authorization controller.
  ///
  /// The injected operations retain the operating-system boundary at one
  /// app-scoped owner while allowing deterministic tests to model permission
  /// and APNs transport independently.
  init(
    notificationCenter: UNUserNotificationCenter = .current(),
    notificationSettingsSnapshot:
      @escaping @MainActor () async -> SystemNotificationAuthorizationSnapshot = {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return .init(settings: settings)
      },
    authorizationRequest: (@MainActor () async throws -> Bool)? = nil,
    remoteRegistration: @escaping @MainActor () -> Void = {
      #if canImport(UIKit)
        UIApplication.shared.registerForRemoteNotifications()
      #elseif canImport(AppKit)
        NSApplication.shared.registerForRemoteNotifications()
      #endif
    }
  ) {
    self.notificationCenter = notificationCenter
    self.notificationSettingsSnapshot = notificationSettingsSnapshot
    self.authorizationRequest =
      authorizationRequest ?? {
        try await notificationCenter.requestAuthorization(options: [.alert, .sound])
      }
    self.remoteRegistration = remoteRegistration
    super.init()
  }

  /// Installs the foreground notification delegate before application launch
  /// completes. The system retains this delegate weakly, so the app-scoped
  /// `shared` owner is required for the lifetime of the process.
  func installDelegate() {
    notificationCenter.delegate = self
  }

  /// Re-reads system notification settings and retries APNs registration.
  ///
  /// The app calls this on launch and whenever its scene becomes active because
  /// Settings changes can occur while Tinycurve is backgrounded. APNs device
  /// registration is independent of alert authorization: CloudKit's silent
  /// sync pushes must continue to reach a user who denies visible alerts.
  /// Re-registering is intentional because a previous registration may have
  /// failed transiently.
  func refresh() async {
    await refreshSettings()
    registerForRemoteNotifications()
  }

  /// Re-reads system notification settings without changing APNs transport.
  ///
  /// App launch registers with APNs from the application delegate before
  /// SwiftUI starts its root scene. This separate operation lets that root
  /// render current Settings state without issuing a redundant registration.
  func refreshSettings() async {
    status = .init(snapshot: await notificationSettingsSnapshot())
  }

  /// Requests only the alert and sound capabilities used by shared-Vault Pulse
  /// notifications. Tinycurve never requests badge permission.
  ///
  /// Callers own the user-facing context: Settings may invoke this explicitly,
  /// while collaboration invokes it only after a confirmed owner share or a
  /// participant's accepted share has completed its initial import. Concurrent
  /// callers are coalesced so the operating system receives at most one request.
  func requestAuthorization() async {
    guard isAuthorizationRequestInFlight == false else { return }
    isAuthorizationRequestInFlight = true
    defer { isAuthorizationRequestInFlight = false }

    if case .unresolved = status {
      await refresh()
    }

    guard case .notDetermined = status else { return }

    do {
      _ = try await authorizationRequest()
    } catch {
      Self.logger.error(
        "Notification authorization request failed: \(error.localizedDescription, privacy: .public)"
      )
    }

    await refresh()
  }

  /// Opens the OS notification settings without relying on undocumented URL
  /// schemes. iOS uses Apple's documented app notification-settings URL; native
  /// macOS opens System Settings at its general entry point.
  func openSystemNotificationSettings() {
    #if canImport(UIKit)
      guard let settingsURL = URL(string: UIApplication.openNotificationSettingsURLString) else {
        return
      }
      UIApplication.shared.open(settingsURL)
    #elseif canImport(AppKit)
      let settingsURL = URL(
        filePath: "/System/Applications/System Settings.app",
        directoryHint: .isDirectory
      )
      NSWorkspace.shared.open(settingsURL)
    #endif
  }

  /// Records an APNs registration failure for diagnostics. The next active
  /// refresh retries registration; no token is cached, uploaded, or used to
  /// unregister from notifications.
  func noteRemoteRegistrationFailure(_ error: any Error) {
    Self.logger.error(
      "Remote notification registration failed: \(error.localizedDescription, privacy: .public)")
  }

  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler:
      @escaping @Sendable (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler(SystemNotificationForegroundPolicy.presentationOptions(for: notification))
  }

  /// Handles a system notification tap without inferring a Vault or Card from
  /// a `CKDatabaseNotification`. Normal launch-time sync remains authoritative.
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping @Sendable () -> Void
  ) {
    completionHandler()
  }

  /// Registers this device with APNs regardless of visible-notification
  /// authorization.
  ///
  /// The registration supports both direct visible Pulse pushes and CloudKit's
  /// silent synchronization transport. It never stores or uploads the device
  /// token, and Tinycurve never unregisters it based on an alert choice.
  func registerForRemoteNotifications() {
    remoteRegistration()
  }
}

/// A lightweight, testable snapshot of system notification settings.
///
/// `UNNotificationSettings` has no public initializer, so this value isolates
/// the state mapping from UserNotifications while retaining all data Settings
/// needs to display authorization accurately.
struct SystemNotificationAuthorizationSnapshot: Equatable, Sendable {

  /// Authorization categories that affect Tinycurve's notification behavior.
  enum Authorization: Equatable, Sendable {
    case notDetermined
    case denied
    case authorized
    case provisional
    case ephemeral
  }

  /// A single system interaction setting used by Tinycurve's UI projection.
  enum Interaction: Equatable, Sendable {
    case enabled
    case disabled
  }

  let authorization: Authorization
  let alert: Interaction
  let sound: Interaction

  init(
    authorization: Authorization,
    alert: Interaction,
    sound: Interaction
  ) {
    self.authorization = authorization
    self.alert = alert
    self.sound = sound
  }

  init(settings: UNNotificationSettings) {
    self.init(
      authorization: Self.authorization(from: settings.authorizationStatus),
      alert: Self.interaction(from: settings.alertSetting),
      sound: Self.interaction(from: settings.soundSetting)
    )
  }

  private static func authorization(
    from status: UNAuthorizationStatus
  ) -> Authorization {
    switch status {
    case .notDetermined:
      .notDetermined
    case .denied:
      .denied
    case .authorized:
      .authorized
    case .provisional:
      .provisional
    case .ephemeral:
      .ephemeral
    @unknown default:
      .denied
    }
  }

  private static func interaction(
    from setting: UNNotificationSetting
  ) -> Interaction {
    switch setting {
    case .enabled:
      .enabled
    case .disabled, .notSupported:
      .disabled
    @unknown default:
      .disabled
    }
  }
}

extension SystemNotificationAuthorization.Status {

  init(snapshot: SystemNotificationAuthorizationSnapshot) {
    let isAlertEnabled: Bool
    switch snapshot.alert {
    case .enabled:
      isAlertEnabled = true
    case .disabled:
      isAlertEnabled = false
    }

    let isSoundEnabled: Bool
    switch snapshot.sound {
    case .enabled:
      isSoundEnabled = true
    case .disabled:
      isSoundEnabled = false
    }

    switch snapshot.authorization {
    case .notDetermined:
      self = .notDetermined
    case .denied:
      self = .denied
    case .authorized, .ephemeral:
      self = .enabled(.immediate(alert: isAlertEnabled, sound: isSoundEnabled))
    case .provisional:
      self = .enabled(.quiet(alert: isAlertEnabled, sound: isSoundEnabled))
    }
  }
}

/// Data needed to identify a foreground CloudKit Pulse without inferring
/// behavior for unrelated notifications.
nonisolated struct SystemNotificationForegroundPayload: Equatable, Sendable {
  let subscriptionID: String?
}

/// Foreground presentation policy for direct CloudKit notifications.
nonisolated enum SystemNotificationForegroundPolicy {

  /// Decides system presentation without using current Vault, scene, or app UI
  /// state. A known visible Pulse always uses the requested system UI; an
  /// unknown notification gets no new foreground behavior from Tinycurve.
  static func presentationOptions(
    for payload: SystemNotificationForegroundPayload
  ) -> UNNotificationPresentationOptions {
    if VaultNotificationPulseSubscription.isVisibleNotificationSubscription(payload.subscriptionID)
    {
      return [.banner, .list, .sound]
    }

    return []
  }

  /// Extracts the direct CloudKit subscription identity from a received system
  /// notification and routes it through the pure presentation policy.
  static func presentationOptions(
    for notification: UNNotification
  ) -> UNNotificationPresentationOptions {
    let content = notification.request.content
    let cloudKitNotification =
      CKNotification(
        fromRemoteNotificationDictionary: content.userInfo
      ) as? CKDatabaseNotification
    return presentationOptions(
      for: SystemNotificationForegroundPayload(
        subscriptionID: cloudKitNotification?.subscriptionID
      )
    )
  }
}
