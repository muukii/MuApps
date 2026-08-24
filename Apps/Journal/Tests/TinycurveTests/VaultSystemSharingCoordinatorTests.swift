import JournalVault
import Testing

@testable import Tinycurve

@Suite("Vault system sharing coordinator")
@MainActor
struct VaultSystemSharingCoordinatorTests {

  @Test("Notification authorization waits for all success facts in any callback order")
  func waitsForAllSuccessFacts() {
    var lifecycle = VaultOwnerSharePresentationLifecycle(vaultID: VaultID())

    lifecycle.recordPresentationDismissal()
    lifecycle.recordSystemShareSave()
    #expect(!lifecycle.isReadyForNotificationAuthorization)

    lifecycle.recordActivityCompletion(true)
    #expect(lifecycle.isReadyForNotificationAuthorization)
  }

  @Test("A confirmed collaborative owner share invokes authorization")
  func requestsAuthorizationForConfirmedOwnerCollaboration() async {
    let vaultID = VaultID()
    var lifecycle = VaultOwnerSharePresentationLifecycle(vaultID: vaultID)
    lifecycle.recordActivityCompletion(true)
    lifecycle.recordPresentationDismissal()
    lifecycle.recordSystemShareSave()
    let descriptor = VaultDescriptor(
      vaultID: vaultID,
      title: "Shared Vault",
      ownership: .owned,
      isShared: true,
      participantCount: 2
    )
    let state = VaultSystemSharingCoordinatorTestState()

    let didRequest = await VaultOwnerNotificationAuthorizationRequest.performIfEligible(
      after: .refreshed,
      presentation: lifecycle,
      descriptor: descriptor,
      requestAuthorization: { state.requestCount += 1 }
    )

    #expect(didRequest)
    #expect(state.requestCount == 1)
  }

  @Test("A failed refresh or non-collaborative descriptor never invokes authorization")
  func rejectsUnconfirmedOwnerCollaboration() async {
    let vaultID = VaultID()
    var lifecycle = VaultOwnerSharePresentationLifecycle(vaultID: vaultID)
    lifecycle.recordActivityCompletion(true)
    lifecycle.recordPresentationDismissal()
    lifecycle.recordSystemShareSave()
    let ownerOnlyDescriptor = VaultDescriptor(
      vaultID: vaultID,
      title: "Owner Only",
      ownership: .owned,
      isShared: true,
      participantCount: 1
    )
    let participantDescriptor = VaultDescriptor(
      vaultID: vaultID,
      title: "Participant Vault",
      ownership: .participant,
      isShared: true,
      participantCount: 2,
      permission: .readWrite
    )
    let state = VaultSystemSharingCoordinatorTestState()

    let didRequestAfterFailure = await VaultOwnerNotificationAuthorizationRequest.performIfEligible(
      after: .failed,
      presentation: lifecycle,
      descriptor: ownerOnlyDescriptor,
      requestAuthorization: { state.requestCount += 1 }
    )
    let didRequestForOwnerOnly = await VaultOwnerNotificationAuthorizationRequest.performIfEligible(
      after: .refreshed,
      presentation: lifecycle,
      descriptor: ownerOnlyDescriptor,
      requestAuthorization: { state.requestCount += 1 }
    )
    let didRequestForParticipant =
      await VaultOwnerNotificationAuthorizationRequest.performIfEligible(
        after: .refreshed,
        presentation: lifecycle,
        descriptor: participantDescriptor,
        requestAuthorization: { state.requestCount += 1 }
      )

    #expect(!didRequestAfterFailure)
    #expect(!didRequestForOwnerOnly)
    #expect(!didRequestForParticipant)
    #expect(state.requestCount == 0)
  }

  @Test("Participant authorization runs only after a successful initial import")
  func requestsAuthorizationAfterParticipantImport() async throws {
    let state = VaultSystemSharingCoordinatorTestState()

    let didRequest = try await VaultParticipantNotificationAuthorizationRequest.acceptShare(
      isCollaborationEnabled: true,
      acceptShare: { state.events.append(.acceptedAndImported) },
      requestAuthorization: { state.events.append(.requestedAuthorization) }
    )

    #expect(didRequest)
    #expect(state.events == [.acceptedAndImported, .requestedAuthorization])
  }

  @Test("Participant acceptance failure never requests authorization")
  func suppressesAuthorizationAfterParticipantFailure() async {
    let state = VaultSystemSharingCoordinatorTestState()

    await #expect(throws: VaultSystemSharingCoordinatorTestError.self) {
      try await VaultParticipantNotificationAuthorizationRequest.acceptShare(
        isCollaborationEnabled: true,
        acceptShare: {
          state.events.append(.acceptanceFailed)
          throw VaultSystemSharingCoordinatorTestError()
        },
        requestAuthorization: { state.events.append(.requestedAuthorization) }
      )
    }

    #expect(state.events == [.acceptanceFailed])
  }

  @Test("Cancellation is terminal despite late activity and observer callbacks")
  func ignoresLateCallbacksAfterCancellation() {
    var lifecycle = VaultOwnerSharePresentationLifecycle(vaultID: VaultID())

    lifecycle.recordActivityCompletion(false)
    lifecycle.recordPresentationDismissal()
    lifecycle.recordSystemShareSave()
    lifecycle.recordActivityCompletion(true)

    #expect(lifecycle.isTerminal)
    #expect(!lifecycle.isReadyForNotificationAuthorization)
  }

  @Test("A failed observer save cannot be revived by a later save")
  func ignoresLateSaveAfterObserverFailure() {
    var lifecycle = VaultOwnerSharePresentationLifecycle(vaultID: VaultID())

    lifecycle.recordSystemShareFailure()
    lifecycle.recordSystemShareSave()
    lifecycle.recordPresentationDismissal()
    lifecycle.recordActivityCompletion(true)

    #expect(lifecycle.isTerminal)
    #expect(!lifecycle.isReadyForNotificationAuthorization)
  }
}

/// Mutable main-actor state shared by asynchronous system-sharing tests.
@MainActor
private final class VaultSystemSharingCoordinatorTestState {
  enum Event: Equatable {
    case acceptedAndImported
    case acceptanceFailed
    case requestedAuthorization
  }

  var requestCount = 0
  var events: [Event] = []
}

/// Expected participant-acceptance failure used by ordering tests.
private struct VaultSystemSharingCoordinatorTestError: Error {}
