import Foundation
import JournalVault
import Testing
import UserNotifications

@testable import Tinycurve

@Suite("System notification authorization")
@MainActor
struct SystemNotificationAuthorizationTests {

  @Test("Maps UserNotifications settings into the app-scoped status")
  func mapsSystemSettings() {
    #expect(
      SystemNotificationAuthorization.Status(
        snapshot: .init(
          authorization: .notDetermined,
          alert: .disabled,
          sound: .disabled
        )
      ) == .notDetermined
    )
    #expect(
      SystemNotificationAuthorization.Status(
        snapshot: .init(
          authorization: .denied,
          alert: .disabled,
          sound: .disabled
        )
      ) == .denied
    )
    #expect(
      SystemNotificationAuthorization.Status(
        snapshot: .init(
          authorization: .authorized,
          alert: .enabled,
          sound: .disabled
        )
      ) == .enabled(.immediate(alert: true, sound: false))
    )
    #expect(
      SystemNotificationAuthorization.Status(
        snapshot: .init(
          authorization: .provisional,
          alert: .disabled,
          sound: .disabled
        )
      ) == .enabled(.quiet(alert: false, sound: false))
    )
  }

  @Test("Requests the system prompt only while authorization is not determined")
  func requestsAuthorizationOnlyWhenNotDetermined() async {
    let state = SystemNotificationAuthorizationTestState(
      snapshot: .init(
        authorization: .notDetermined,
        alert: .disabled,
        sound: .disabled
      )
    )
    let authorization = SystemNotificationAuthorization(
      notificationSettingsSnapshot: { state.snapshot },
      authorizationRequest: {
        state.requestCount += 1
        state.snapshot = .init(
          authorization: .authorized,
          alert: .enabled,
          sound: .enabled
        )
        return true
      },
      remoteRegistration: {}
    )

    await authorization.requestAuthorization()
    await authorization.requestAuthorization()

    #expect(state.requestCount == 1)
    #expect(authorization.status == .enabled(.immediate(alert: true, sound: true)))

    let deniedAuthorization = SystemNotificationAuthorization(
      notificationSettingsSnapshot: {
        .init(
          authorization: .denied,
          alert: .disabled,
          sound: .disabled
        )
      },
      authorizationRequest: {
        state.requestCount += 1
        return false
      },
      remoteRegistration: {}
    )

    await deniedAuthorization.requestAuthorization()

    #expect(state.requestCount == 1)
    #expect(deniedAuthorization.status == .denied)
  }

  @Test("Concurrent contextual requests are coalesced")
  func coalescesConcurrentAuthorizationRequests() async {
    let state = SystemNotificationAuthorizationTestState(
      snapshot: .init(
        authorization: .notDetermined,
        alert: .disabled,
        sound: .disabled
      )
    )
    let authorization = SystemNotificationAuthorization(
      notificationSettingsSnapshot: { state.snapshot },
      authorizationRequest: {
        state.requestCount += 1
        return await withCheckedContinuation { continuation in
          state.requestContinuation = continuation
        }
      },
      remoteRegistration: {}
    )

    let firstRequest = Task { @MainActor in
      await authorization.requestAuthorization()
    }
    while state.requestContinuation == nil {
      await Task.yield()
    }

    let overlappingRequest = Task { @MainActor in
      await authorization.requestAuthorization()
      state.didFinishOverlappingRequest = true
    }
    while state.didFinishOverlappingRequest == false {
      await Task.yield()
    }

    #expect(state.requestCount == 1)
    state.snapshot = .init(
      authorization: .authorized,
      alert: .enabled,
      sound: .enabled
    )
    state.requestContinuation?.resume(returning: true)
    state.requestContinuation = nil
    _ = await firstRequest.value
    _ = await overlappingRequest.value

    #expect(state.requestCount == 1)
    #expect(authorization.status == .enabled(.immediate(alert: true, sound: true)))
  }

  @Test("Denied alerts do not disable APNs registration")
  func registersForRemoteNotificationsWhenAlertsAreDenied() async {
    var registrations = 0
    let authorization = SystemNotificationAuthorization(
      notificationSettingsSnapshot: {
        .init(
          authorization: .denied,
          alert: .disabled,
          sound: .disabled
        )
      },
      remoteRegistration: {
        registrations += 1
      }
    )

    await authorization.refresh()

    #expect(authorization.status == .denied)
    #expect(registrations == 1)
  }

  @Test("Only visible Pulse subscriptions override foreground presentation")
  func filtersForegroundNotifications() {
    #expect(
      VaultNotificationPulseSubscription.titleLocalizationKey
        == "VAULT_ACTIVITY_NOTIFICATION_TITLE"
    )
    #expect(
      VaultNotificationPulseSubscription.bodyLocalizationKey
        == "VAULT_ACTIVITY_NOTIFICATION_BODY"
    )

    let pulseOptions = SystemNotificationForegroundPolicy.presentationOptions(
      for: .init(
        subscriptionID: VaultNotificationPulseSubscription.privateDatabaseIdentifier
      )
    )
    #expect(pulseOptions == [.banner, .list, .sound])

    let sharedPulseOptions = SystemNotificationForegroundPolicy.presentationOptions(
      for: .init(
        subscriptionID: VaultNotificationPulseSubscription.sharedDatabaseIdentifier
      )
    )
    #expect(sharedPulseOptions == [.banner, .list, .sound])

    let nonPulseOptions = SystemNotificationForegroundPolicy.presentationOptions(
      for: .init(
        subscriptionID: "tinycurve.vault-sync.private.v1"
      )
    )
    #expect(nonPulseOptions.isEmpty)

    let unknownOptions = SystemNotificationForegroundPolicy.presentationOptions(
      for: .init(
        subscriptionID: nil
      )
    )
    #expect(unknownOptions.isEmpty)
  }

  @Test("Test-host launch never selects the CloudKit runtime")
  func selectsLoggingRuntimeForHostedTests() {
    #expect(
      TinycurveRuntimeLaunchPolicy.runtimeMode(
        environment: ["XCTestConfigurationFilePath": "/tmp/Tinycurve.xctestconfiguration"]
      ) == .logging
    )
    #expect(
      TinycurveRuntimeLaunchPolicy.runtimeMode(
        environment: ["XCTestBundlePath": "/tmp/TinycurveTests.xctest"]
      ) == .logging
    )
    #expect(
      TinycurveRuntimeLaunchPolicy.runtimeMode(environment: ["PATH": "/usr/bin"]) == .cloudKit
    )
  }

  @Test("Visible Pulse localization resources remain in the app bundle")
  func retainsVisiblePulseLocalizationResources() throws {
    let appBundle = Bundle(for: TinycurveAppDelegate.self)
    let expectedValues = [
      (
        locale: "en",
        title: "Tinycurve",
        body: "There's an update in a shared Vault."
      ),
      (
        locale: "ja",
        title: "Tinycurve",
        body: "共有Vaultに更新があります。"
      ),
    ]

    for expected in expectedValues {
      let localizationURL = try #require(
        appBundle.url(forResource: expected.locale, withExtension: "lproj")
      )
      let localizationBundle = try #require(Bundle(url: localizationURL))
      #expect(
        localizationBundle.localizedString(
          forKey: VaultNotificationPulseSubscription.titleLocalizationKey,
          value: nil,
          table: "Localizable"
        ) == expected.title
      )
      #expect(
        localizationBundle.localizedString(
          forKey: VaultNotificationPulseSubscription.bodyLocalizationKey,
          value: nil,
          table: "Localizable"
        ) == expected.body
      )
    }
  }
}

/// Main-actor storage for deterministic permission-request tests.
///
/// Reference semantics avoid mutable local captures in closures that Xcode may
/// treat as concurrently executing while preserving the production actor
/// boundary used by ``SystemNotificationAuthorization``.
@MainActor
private final class SystemNotificationAuthorizationTestState {
  var snapshot: SystemNotificationAuthorizationSnapshot
  var requestCount = 0
  var requestContinuation: CheckedContinuation<Bool, Never>?
  var didFinishOverlappingRequest = false

  init(snapshot: SystemNotificationAuthorizationSnapshot) {
    self.snapshot = snapshot
  }
}
