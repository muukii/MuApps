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
  }
}
