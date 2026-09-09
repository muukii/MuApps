import Foundation
import Testing

@testable import JournalVault

@MainActor
struct VaultSyncObservationTests {

  @Test("Offline runtime projects an independent idle state for each database")
  func offlineRuntimeStartsIdle() throws {
    let layout = makeTemporaryLayout()
    let catalog = try VaultCatalogStore.open(layout: layout)
    let runtime = try VaultCloudDataRuntimeFactory.offline(
      layout: layout,
      catalog: catalog
    )

    let snapshot = runtime.syncObservation.snapshot

    #expect(snapshot.privateDatabase.isSynchronizing == false)
    #expect(snapshot.privateDatabase.activeFetchZoneCount == 0)
    #expect(snapshot.sharedDatabase.isSynchronizing == false)
    #expect(snapshot.sharedDatabase.activeFetchZoneCount == 0)
    #expect(snapshot.isSynchronizing == false)
    #expect(snapshot.latestFailure == nil)
    #expect(runtime.syncObservation.availability == .offline)
  }

  @Test("A fetch success cannot hide an unresolved send failure")
  func failureRecoveryMatchesOperation() {
    let failedAt = Date(timeIntervalSince1970: 100)
    let failure = VaultSyncObservation.Failure(
      databaseScope: .privateDatabase,
      operation: .sendingChanges,
      zoneName: nil,
      message: "Send failed",
      occurredAt: failedAt
    )
    let fetchRecovered = VaultSyncObservation.DatabaseActivity(
      isFetchingChanges: false,
      isSendingChanges: false,
      activeFetchZoneCount: 0,
      lastFetchCompletedAt: failedAt.addingTimeInterval(10),
      lastSendCompletedAt: failedAt.addingTimeInterval(-10),
      latestFailure: failure
    )
    #expect(fetchRecovered.hasUnresolvedFailure)

    let sendRecovered = VaultSyncObservation.DatabaseActivity(
      isFetchingChanges: false,
      isSendingChanges: false,
      activeFetchZoneCount: 0,
      lastFetchCompletedAt: nil,
      lastSendCompletedAt: failedAt.addingTimeInterval(10),
      latestFailure: failure
    )
    #expect(sendRecovered.hasUnresolvedFailure == false)
  }
}
