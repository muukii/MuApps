import Foundation
import Testing

@testable import JournalVault

@MainActor
struct VaultSyncObservationTests {

  @Test("Nested database and zone fetch phases remain active until every phase completes")
  func nestedFetchPhases() {
    let observation = VaultSyncObservation()
    let completion = Date(timeIntervalSince1970: 1_000)

    observation.willFetchChanges(.privateDatabase, generation: 0)
    observation.willFetchRecordZoneChanges(
      .privateDatabase,
      generation: 0,
      zoneName: "vault-a"
    )
    observation.willFetchRecordZoneChanges(
      .privateDatabase,
      generation: 0,
      zoneName: "vault-a"
    )

    #expect(observation.snapshot.privateDatabase.isFetchingChanges)
    #expect(observation.snapshot.privateDatabase.activeFetchZoneCount == 1)

    observation.didFetchRecordZoneChanges(
      .privateDatabase,
      generation: 0,
      zoneName: "vault-a"
    )
    observation.didFetchChanges(
      .privateDatabase,
      generation: 0,
      completedAt: completion
    )

    #expect(observation.snapshot.privateDatabase.isFetchingChanges)
    #expect(observation.snapshot.privateDatabase.lastFetchCompletedAt == completion)

    observation.didFetchRecordZoneChanges(
      .privateDatabase,
      generation: 0,
      zoneName: "vault-a"
    )

    #expect(observation.snapshot.privateDatabase.isFetchingChanges == false)
    #expect(observation.snapshot.privateDatabase.activeFetchZoneCount == 0)
  }

  @Test("Private send and shared fetch contribute independently to aggregate activity")
  func databaseScopesRemainIndependent() {
    let observation = VaultSyncObservation()

    observation.willSendChanges(.privateDatabase, generation: 0)
    observation.willFetchChanges(.sharedDatabase, generation: 0)

    #expect(observation.snapshot.isSendingChanges)
    #expect(observation.snapshot.isFetchingChanges)
    #expect(observation.snapshot.isSynchronizing)

    observation.didSendChanges(.privateDatabase, generation: 0)

    #expect(observation.snapshot.privateDatabase.isSynchronizing == false)
    #expect(observation.snapshot.sharedDatabase.isFetchingChanges)
    #expect(observation.snapshot.isSynchronizing)

    observation.didFetchChanges(.sharedDatabase, generation: 0)

    #expect(observation.snapshot.isSynchronizing == false)
  }

  @Test("Reset invalidates late callbacks from a replaced engine generation")
  func staleGenerationIsIgnored() {
    let observation = VaultSyncObservation()
    let staleCompletion = Date(timeIntervalSince1970: 2_000)

    observation.willSendChanges(.privateDatabase, generation: 0)
    observation.reset(.privateDatabase, generation: 1)
    observation.didSendChanges(
      .privateDatabase,
      generation: 0,
      completedAt: staleCompletion
    )
    observation.willFetchChanges(.privateDatabase, generation: 0)

    #expect(observation.snapshot.privateDatabase.isSynchronizing == false)
    #expect(observation.snapshot.privateDatabase.lastSendCompletedAt == nil)

    observation.willSendChanges(.privateDatabase, generation: 1)

    #expect(observation.snapshot.privateDatabase.isSendingChanges)

    observation.reset(.privateDatabase, generation: 2)
    observation.reset(.privateDatabase, generation: 1)
    observation.willFetchChanges(.privateDatabase, generation: 2)

    #expect(observation.snapshot.privateDatabase.isFetchingChanges)
  }

  @Test("Unmatched completion callbacks never underflow or fabricate timestamps")
  func unmatchedCompletionIsIgnored() {
    let observation = VaultSyncObservation()

    observation.didFetchChanges(.privateDatabase, generation: 0)
    observation.didFetchRecordZoneChanges(
      .privateDatabase,
      generation: 0,
      zoneName: "vault-a"
    )
    observation.didSendChanges(.privateDatabase, generation: 0)

    #expect(observation.snapshot.privateDatabase.isSynchronizing == false)
    #expect(observation.snapshot.privateDatabase.lastFetchCompletedAt == nil)
    #expect(observation.snapshot.privateDatabase.lastSendCompletedAt == nil)
  }

  @Test("Latest failures are retained per database scope and cleared by its reset")
  func failureRetentionAndReset() {
    let observation = VaultSyncObservation()
    let occurredAt = Date(timeIntervalSince1970: 3_000)
    let failure = VaultSyncObservation.Failure(
      databaseScope: .sharedDatabase,
      operation: .fetchingChanges,
      zoneName: "vault-b",
      errorCode: 4,
      message: "Network unavailable",
      occurredAt: occurredAt
    )

    observation.recordFailure(failure, generation: 0)

    #expect(observation.snapshot.sharedDatabase.latestFailure == failure)
    #expect(observation.snapshot.latestFailure == failure)

    observation.reset(.sharedDatabase, generation: 1)

    #expect(observation.snapshot.sharedDatabase.latestFailure == nil)
    #expect(observation.snapshot.latestFailure == nil)
  }
}
