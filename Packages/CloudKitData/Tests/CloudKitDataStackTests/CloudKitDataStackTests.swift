import CloudKit
import CloudKitData
import CloudKitDataConsumerFixture
import Foundation
import SwiftData
import Testing

@testable import CloudKitDataStack

@Suite(.serialized)
struct CloudKitDataStackTests {
  @Test
  @MainActor
  func offlineStackOwnsOneStableReadyStore() async throws {
    let stack = try makeStack(location: .inMemory)
    let storeID = CloudDataStoreID(rawValue: "primary")
    let store = try #require(stack.store(for: storeID))

    #expect(stack.storeIDs == [storeID])
    #expect(stack.store(for: storeID) === store)
    #expect(stack.observation.transportAvailability == .offline)
    #expect(stack.observation.pendingMutationCount == 0)
    guard case .ready = stack.observation.localStores[storeID] else {
      Issue.record("the known local store should be ready")
      return
    }

    await stack.start()
    #expect(stack.observation.transportAvailability == .offline)
  }

  @Test
  @MainActor
  func authoredTransactionCommitsAndCoalescesOutboxWork() throws {
    let stack = try makeStack(location: .inMemory)
    let store = try #require(stack.store(for: .init(rawValue: "primary")))
    let card = Card(kind: .text, body: "before", createdAt: .now)

    try store.transaction { transaction in
      try transaction.insert(card)
    }
    #expect(try store.pendingMutationCount() == 1)
    #expect(stack.observation.pendingMutationCount == 1)

    try store.transaction { transaction in
      card.body = "after"
      try transaction.synchronize(card)
    }
    #expect(try store.pendingMutationCount() == 1)

    // The save was never staged and has no server metadata, so the insert and
    // delete collapse to no remote operation in the same durable store.
    try store.transaction { transaction in
      try transaction.delete(card)
    }
    #expect(try store.pendingMutationCount() == 0)
    #expect(stack.observation.pendingMutationCount == 0)
    #expect(
      try store.modelContainer.mainContext.fetchCount(FetchDescriptor<Card>()) == 0
    )
  }

  @Test
  @MainActor
  func authoredDeleteRejectsAnEmptyRecordName() throws {
    let stack = try makeStack(location: .inMemory)
    let store = try #require(stack.store(for: .init(rawValue: "primary")))
    let model = StringIdentityModel(recordName: "", value: "invalid")

    #expect(
      throws: CloudDataTransactionError.emptyRecordName(
        recordType: "StringIdentity"
      )
    ) {
      try store.transaction { transaction in
        try transaction.delete(model)
      }
    }
    #expect(try store.pendingMutationCount() == 0)
  }

  @Test
  @MainActor
  func authoredTransactionRejectsNestedCommits() throws {
    let stack = try makeStack(location: .inMemory)
    let store = try #require(stack.store(for: .init(rawValue: "primary")))

    #expect(throws: CloudDataTransactionError.nestedTransaction) {
      try store.transaction { _ in
        try store.transaction { _ in }
      }
    }
    #expect(try store.pendingMutationCount() == 0)
  }

  @Test
  @MainActor
  func fileStoreRecoversDurableOutboxAcrossStackRestart() async throws {
    let rootURL = temporaryDirectoryURL()
    let recordID = UUID()

    do {
      let stack = try makeStack(
        location: .file(rootURL.appendingPathComponent("content.store")),
        rootURL: rootURL
      )
      let store = try #require(stack.store(for: .init(rawValue: "primary")))
      try store.transaction { transaction in
        try transaction.insert(
          Card(
            id: recordID,
            kind: .todo,
            body: "survives",
            createdAt: .now
          )
        )
      }
      #expect(try store.pendingMutationCount() == 1)
    }

    do {
      let stack = try makeStack(
        location: .file(rootURL.appendingPathComponent("content.store")),
        rootURL: rootURL
      )
      let store = try #require(stack.store(for: .init(rawValue: "primary")))
      #expect(stack.observation.pendingMutationCount == 1)
      #expect(try store.pendingMutationCount() == 1)

      let reseeded = try await store.syncDatabase.pendingChanges(
        resetStaging: true
      )
      #expect(reseeded.count == 1)
      #expect(reseeded.first?.recordName == recordID.uuidString)

      let fetched =
        try Card.cloudModelRegistration.fetch(
          recordName: recordID.uuidString,
          in: store.modelContainer.mainContext
        ) as? Card
      #expect(fetched?.body == "survives")
    }

    try FileManager.default.removeItem(at: rootURL)
  }

  @Test
  @MainActor
  func acknowledgementDoesNotConsumeAReenqueuedRevision() async throws {
    let stack = try makeStack(location: .inMemory)
    let store = try #require(stack.store(for: .init(rawValue: "primary")))
    let card = Card(kind: .text, body: "first", createdAt: .now)
    try store.transaction { transaction in
      try transaction.insert(card)
    }

    let database = store.syncDatabase
    let firstOutgoing = try #require(
      try await database.prepareOutgoingSave(recordName: card.id.uuidString)
    )
    #expect(try await database.metrics().stagedCount == 1)

    try store.transaction { transaction in
      card.body = "second"
      try transaction.synchronize(card)
    }
    #expect(try await database.metrics().stagedCount == 0)

    let recordID = cloudRecordID(recordName: card.id.uuidString)
    let firstAcknowledgement = try CloudKitRecordAdapter.makeRecord(
      from: firstOutgoing,
      descriptor: Card.cloudModelRegistration.descriptor,
      recordID: recordID
    )
    let afterStaleAcknowledgement = try await database.acknowledgeSavedRecord(
      recordType: "Card",
      recordName: card.id.uuidString,
      systemFieldsData: CloudKitRecordAdapter.encodeSystemFields(
        of: firstAcknowledgement
      )
    )
    #expect(afterStaleAcknowledgement.pendingCount == 1)

    let secondOutgoing = try #require(
      try await database.prepareOutgoingSave(recordName: card.id.uuidString)
    )
    #expect(secondOutgoing.snapshot.fields["body"] == .string("second"))
    let secondAcknowledgement = try CloudKitRecordAdapter.makeRecord(
      from: secondOutgoing,
      descriptor: Card.cloudModelRegistration.descriptor,
      recordID: recordID
    )
    let finalMetrics = try await database.acknowledgeSavedRecord(
      recordType: "Card",
      recordName: card.id.uuidString,
      systemFieldsData: CloudKitRecordAdapter.encodeSystemFields(
        of: secondAcknowledgement
      )
    )
    #expect(finalMetrics.pendingCount == 0)
  }

  @Test
  @MainActor
  func saveAcknowledgementDoesNotConsumeANewerDelete() async throws {
    let stack = try makeStack(location: .inMemory)
    let store = try #require(stack.store(for: .init(rawValue: "primary")))
    let card = Card(kind: .text, body: "delete me", createdAt: .now)
    try store.transaction { transaction in
      try transaction.insert(card)
    }

    let database = store.syncDatabase
    let outgoingSave = try #require(
      try await database.prepareOutgoingSave(recordName: card.id.uuidString)
    )
    try store.transaction { transaction in
      try transaction.delete(card)
    }

    let pendingAfterDelete = try await database.pendingChanges(
      resetStaging: false
    )
    #expect(pendingAfterDelete.count == 1)
    #expect(pendingAfterDelete.first?.kind == .delete)

    let acknowledgement = try CloudKitRecordAdapter.makeRecord(
      from: outgoingSave,
      descriptor: Card.cloudModelRegistration.descriptor,
      recordID: cloudRecordID(recordName: card.id.uuidString)
    )
    let metrics = try await database.acknowledgeSavedRecord(
      recordType: "Card",
      recordName: card.id.uuidString,
      systemFieldsData: CloudKitRecordAdapter.encodeSystemFields(
        of: acknowledgement
      )
    )
    #expect(metrics.pendingCount == 1)
    #expect(
      try await database.pendingChanges(resetStaging: false).first?.kind
        == .delete
    )

    #expect(try await database.stageDelete(recordName: card.id.uuidString))
    let finalMetrics = try await database.acknowledgeDeletedRecord(
      recordName: card.id.uuidString
    )
    #expect(finalMetrics.pendingCount == 0)
  }

  @Test
  @MainActor
  func remoteImportMaterializesAndMergesWithoutOutboxEcho() async throws {
    let stack = try makeStack(location: .inMemory)
    let store = try #require(stack.store(for: .init(rawValue: "primary")))
    let card = Card(kind: .todo, body: "remote", createdAt: .now)
    let registration = Card.cloudModelRegistration
    let firstSnapshot = try registration.makeSnapshot(from: card)
    let record = CKRecord(
      recordType: "Card",
      recordID: cloudRecordID(recordName: card.id.uuidString)
    )

    let firstOutcome = try await store.syncDatabase.applyRemoteSave(
      recordType: "Card",
      snapshot: firstSnapshot,
      systemFieldsData: CloudKitRecordAdapter.encodeSystemFields(of: record)
    )
    #expect(firstOutcome == .inserted)
    #expect(try await store.syncDatabase.metrics().pendingCount == 0)

    var changedFields = firstSnapshot.fields
    changedFields["body"] = .string("merged")
    let secondOutcome = try await store.syncDatabase.applyRemoteSave(
      recordType: "Card",
      snapshot: CloudRecordSnapshot(
        recordName: firstSnapshot.recordName,
        fields: changedFields
      ),
      systemFieldsData: CloudKitRecordAdapter.encodeSystemFields(of: record)
    )
    #expect(secondOutcome == .merged)
    #expect(try await store.syncDatabase.metrics().pendingCount == 0)

    let verificationContext = ModelContext(store.modelContainer)
    let fetched =
      try registration.fetch(
        recordName: card.id.uuidString,
        in: verificationContext
      ) as? Card
    #expect(fetched?.body == "merged")
  }

  @Test
  @MainActor
  func remoteImportRejectsAPendingRecordTypeCollision() async throws {
    let stack = try makeStack(location: .inMemory)
    let store = try #require(stack.store(for: .init(rawValue: "primary")))
    let card = Card(kind: .text, body: "local", createdAt: .now)
    try store.transaction { transaction in
      try transaction.insert(card)
    }
    let recordName = card.id.uuidString
    let remoteModel = StringIdentityModel(
      recordName: recordName,
      value: "remote"
    )
    let snapshot = try StringIdentityModel.cloudModelRegistration.makeSnapshot(
      from: remoteModel
    )
    let record = CKRecord(
      recordType: "StringIdentity",
      recordID: cloudRecordID(recordName: recordName)
    )

    do {
      _ = try await store.syncDatabase.applyRemoteSave(
        recordType: "StringIdentity",
        snapshot: snapshot,
        systemFieldsData: CloudKitRecordAdapter.encodeSystemFields(of: record)
      )
      Issue.record("a zone-wide record-name collision should be rejected")
    } catch let error as CloudDataStoreRuntimeError {
      #expect(
        error
          == .recordNameCollision(
            recordName: recordName,
            existingRecordType: "Card",
            requestedRecordType: "StringIdentity"
          )
      )
    }
    #expect(try await store.syncDatabase.metrics().pendingCount == 1)
  }

  @Test
  func recordAdapterRoundTripsEveryPrimitiveAndClearsAbsentOptionals() throws {
    let card = Card(
      kind: .text,
      body: "primitive",
      createdAt: Date(timeIntervalSince1970: 1_800_000_000),
      score: nil,
      isPinned: true,
      revision: 9,
      byteSize: 1_024,
      payload: nil,
      location: .init(latitude: 59.3, longitude: 18.0)
    )
    let registration = Card.cloudModelRegistration
    let snapshot = try registration.makeSnapshot(from: card)
    let outgoing = CloudDataOutgoingRecord(
      recordType: "Card",
      snapshot: snapshot,
      systemFieldsData: CloudKitRecordAdapter.encodeSystemFields(
        of: CKRecord(
          recordType: "Card",
          recordID: cloudRecordID(recordName: card.id.uuidString)
        )
      )
    )
    let record = try CloudKitRecordAdapter.makeRecord(
      from: outgoing,
      descriptor: registration.descriptor,
      recordID: cloudRecordID(recordName: card.id.uuidString)
    )

    #expect(record.changedKeys().contains("score"))
    #expect(record.changedKeys().contains("payload"))
    let decoded = try CloudKitRecordAdapter.snapshot(
      from: record,
      descriptor: registration.descriptor
    )
    #expect(decoded == snapshot)

    record["body"] = Int64(42)
    #expect(
      throws: CloudKitRecordAdapterError.invalidField(
        key: "body",
        expected: .string
      )
    ) {
      try CloudKitRecordAdapter.snapshot(
        from: record,
        descriptor: registration.descriptor
      )
    }

    record["body"] = card.body
    record["isPinned"] = 0.5
    #expect(
      throws: CloudKitRecordAdapterError.invalidField(
        key: "isPinned",
        expected: .bool
      )
    ) {
      try CloudKitRecordAdapter.snapshot(
        from: record,
        descriptor: registration.descriptor
      )
    }

    var unexpectedFields = snapshot.fields
    unexpectedFields["future"] = .string("not declared")
    let invalidOutgoing = CloudDataOutgoingRecord(
      recordType: "Card",
      snapshot: .init(
        recordName: snapshot.recordName,
        fields: unexpectedFields
      ),
      systemFieldsData: nil
    )
    #expect(
      throws: CloudKitRecordAdapterError.unexpectedSnapshotField("future")
    ) {
      try CloudKitRecordAdapter.makeRecord(
        from: invalidOutgoing,
        descriptor: registration.descriptor,
        recordID: cloudRecordID(recordName: snapshot.recordName)
      )
    }

    var missingRequiredFields = snapshot.fields
    missingRequiredFields.removeValue(forKey: "body")
    #expect(
      throws: CloudKitRecordAdapterError.missingRequiredSnapshotField("body")
    ) {
      try CloudKitRecordAdapter.makeRecord(
        from: .init(
          recordType: "Card",
          snapshot: .init(
            recordName: snapshot.recordName,
            fields: missingRequiredFields
          ),
          systemFieldsData: nil
        ),
        descriptor: registration.descriptor,
        recordID: cloudRecordID(recordName: snapshot.recordName)
      )
    }

    var wrongKindFields = snapshot.fields
    wrongKindFields["body"] = .int(42)
    #expect(
      throws: CloudKitRecordAdapterError.snapshotFieldKindMismatch(
        key: "body",
        expected: .string,
        actual: .int
      )
    ) {
      try CloudKitRecordAdapter.makeRecord(
        from: .init(
          recordType: "Card",
          snapshot: .init(
            recordName: snapshot.recordName,
            fields: wrongKindFields
          ),
          systemFieldsData: nil
        ),
        descriptor: registration.descriptor,
        recordID: cloudRecordID(recordName: snapshot.recordName)
      )
    }
  }

  @Test
  @MainActor
  func observationUsesCountedOverlappingActivity() throws {
    let stack = try makeStack(location: .inMemory)
    let observation = stack.observation

    observation.willFetch(.private)
    observation.willFetch(.private)
    #expect(observation.isFetchingChanges)
    observation.didFetch(.private)
    #expect(observation.isFetchingChanges)
    observation.didFetch(.private)
    #expect(observation.isFetchingChanges == false)

    observation.willSend(.private)
    observation.didSend(.private, succeeded: false)
    #expect(observation.isSendingChanges == false)
    #expect(
      observation.databaseStates[.private]?.lastSuccessfulSendAt == nil
    )

    observation.willFetch(.private)
    observation.willSend(.private)
    let accountChange = CloudDataAccountChange.signOut(
      previous: .init(rawValue: "previous")
    )
    observation.markAccountChangeRequiresResolution(
      accountChange,
      error: .init(
        category: .account,
        operation: "test",
        message: "test"
      )
    )
    #expect(observation.isSynchronizing == false)
    #expect(
      observation.transportAvailability
        == .accountChangeRequiresResolution(accountChange)
    )
  }

  @Test
  @MainActor
  func cloudConfigurationRejectsAnUnmanagedStoreScope() throws {
    let schema = try CloudDataSchema(models: [Card.self, Attachment.self])
    let store = CloudDataStoreConfiguration(
      id: .init(rawValue: "shared"),
      location: .inMemory,
      remoteZone: .init(
        databaseScope: .shared,
        zoneID: .init(zoneName: "shared-zone", owner: .named("owner"))
      )
    )
    let directory = CloudDataStoreDirectory(
      knownStores: [store],
      engineStateDirectoryURL: temporaryDirectoryURL()
    )

    #expect(
      throws: CloudDataStackSetupError.storeScopeNotEnabled(
        storeID: store.id,
        scope: .shared
      )
    ) {
      try CloudKitDataStack(
        schema: schema,
        stores: directory,
        transport: .cloudKit(
          containerIdentifier: "iCloud.example",
          databaseScopes: [.private]
        )
      )
    }
  }

  @Test
  @MainActor
  func setupRejectsDuplicateDurableStoreFiles() throws {
    let schema = try CloudDataSchema(models: [Card.self])
    let rootURL = temporaryDirectoryURL()
    let storeURL = rootURL.appendingPathComponent("content.store")
    let stores = [
      CloudDataStoreConfiguration(
        id: .init(rawValue: "one"),
        location: .file(storeURL),
        remoteZone: .init(
          databaseScope: .private,
          zoneID: .init(zoneName: "one")
        )
      ),
      CloudDataStoreConfiguration(
        id: .init(rawValue: "two"),
        location: .file(storeURL),
        remoteZone: .init(
          databaseScope: .private,
          zoneID: .init(zoneName: "two")
        )
      ),
    ]

    #expect(
      throws: CloudDataStackSetupError.duplicateStoreFileURL(
        storeURL.standardizedFileURL.resolvingSymlinksInPath()
      )
    ) {
      try CloudKitDataStack(
        schema: schema,
        stores: .init(
          knownStores: stores,
          engineStateDirectoryURL: rootURL.appendingPathComponent("state")
        ),
        transport: .offline
      )
    }
  }

  @Test
  @MainActor
  func setupRejectsCurrentUserAsASharedZoneOwner() throws {
    let schema = try CloudDataSchema(models: [Card.self])
    let store = CloudDataStoreConfiguration(
      id: .init(rawValue: "shared"),
      location: .inMemory,
      remoteZone: .init(
        databaseScope: .shared,
        zoneID: .init(zoneName: "shared-zone")
      )
    )

    #expect(
      throws: CloudDataStackSetupError.sharedZoneRequiresNamedOwner(
        storeID: store.id
      )
    ) {
      try CloudKitDataStack(
        schema: schema,
        stores: .init(
          knownStores: [store],
          engineStateDirectoryURL: temporaryDirectoryURL()
        ),
        transport: .cloudKit(
          containerIdentifier: "iCloud.example",
          databaseScopes: [.shared]
        )
      )
    }
  }

  @Test
  @MainActor
  func cloudConfiguredStackWritesBeforeTransportStarts() throws {
    let rootURL = temporaryDirectoryURL()
    let schema = try CloudDataSchema(models: [Card.self])
    let configuration = CloudDataStoreConfiguration(
      id: .init(rawValue: "primary"),
      location: .inMemory,
      remoteZone: .init(
        databaseScope: .private,
        zoneID: .init(zoneName: "fixture-zone")
      )
    )
    let stack = try CloudKitDataStack(
      schema: schema,
      stores: .init(
        knownStores: [configuration],
        engineStateDirectoryURL: rootURL.appendingPathComponent("engine-state")
      ),
      transport: .cloudKit(
        containerIdentifier: "iCloud.example",
        databaseScopes: [.private]
      )
    )
    let store = try #require(stack.store(for: configuration.id))

    #expect(stack.observation.transportAvailability == .starting)
    try store.transaction { transaction in
      try transaction.insert(
        Card(kind: .text, body: "local first", createdAt: .now)
      )
    }
    #expect(try store.pendingMutationCount() == 1)
    #expect(stack.observation.pendingMutationCount == 1)
  }

  @Test
  func engineStateIsIndependentAndCompatibilityGatedByScope() throws {
    let directoryURL = temporaryDirectoryURL()
    let serialization = try JSONDecoder().decode(
      CKSyncEngine.State.Serialization.self,
      from: Data(#"{"data":""}"#.utf8)
    )
    let stateStore = CloudDataEngineStateStore(
      directoryURL: directoryURL,
      containerIdentifier: "iCloud.example",
      wireSchemaFingerprint: "schema-a",
      replayGeneration: 1
    )

    try stateStore.save(serialization, scope: .private)
    #expect(stateStore.load(scope: .private) != nil)
    #expect(stateStore.load(scope: .shared) == nil)

    let changedSchema = CloudDataEngineStateStore(
      directoryURL: directoryURL,
      containerIdentifier: "iCloud.example",
      wireSchemaFingerprint: "schema-b",
      replayGeneration: 1
    )
    #expect(changedSchema.load(scope: .private) == nil)

    let changedReplayGeneration = CloudDataEngineStateStore(
      directoryURL: directoryURL,
      containerIdentifier: "iCloud.example",
      wireSchemaFingerprint: "schema-a",
      replayGeneration: 2
    )
    #expect(changedReplayGeneration.load(scope: .private) == nil)

    let changedContainer = CloudDataEngineStateStore(
      directoryURL: directoryURL,
      containerIdentifier: "iCloud.other",
      wireSchemaFingerprint: "schema-a",
      replayGeneration: 1
    )
    #expect(changedContainer.load(scope: .private) == nil)

    let accountChange = CloudDataAccountChange.switchAccounts(
      previous: .init(rawValue: "previous"),
      current: .init(rawValue: "current")
    )
    try stateStore.savePendingAccountChange(accountChange)
    #expect(try stateStore.loadPendingAccountChange() == accountChange)
    #expect(
      throws: CloudDataEngineStateStoreError.invalidPendingAccountChange
    ) {
      try changedContainer.loadPendingAccountChange()
    }
    try stateStore.clearPendingAccountChange()
    #expect(try stateStore.loadPendingAccountChange() == nil)
  }

  @Test
  @MainActor
  func pendingAccountChangeSurvivesRestartAndKeepsLocalWritesReady() async throws {
    let rootURL = temporaryDirectoryURL()
    let containerIdentifier = "iCloud.example"
    let schema = try CloudDataSchema(models: [Card.self])
    let stateStore = CloudDataEngineStateStore(
      directoryURL: rootURL.appendingPathComponent("engine-state"),
      containerIdentifier: containerIdentifier,
      wireSchemaFingerprint: schema.wireSchemaFingerprint,
      replayGeneration: schema.replayGeneration
    )
    let accountChange = CloudDataAccountChange.switchAccounts(
      previous: .init(rawValue: "previous"),
      current: .init(rawValue: "current")
    )
    try stateStore.savePendingAccountChange(accountChange)

    let configuration = CloudDataStoreConfiguration(
      id: .init(rawValue: "primary"),
      location: .inMemory,
      remoteZone: .init(
        databaseScope: .private,
        zoneID: .init(zoneName: "fixture-zone")
      )
    )
    let stack = try CloudKitDataStack(
      schema: schema,
      stores: .init(
        knownStores: [configuration],
        engineStateDirectoryURL: stateStore.directoryURL
      ),
      transport: .cloudKit(
        containerIdentifier: containerIdentifier,
        databaseScopes: [.private],
        automaticallySync: false
      )
    )

    await stack.start()
    #expect(
      stack.observation.transportAvailability
        == .accountChangeRequiresResolution(accountChange)
    )

    let store = try #require(stack.store(for: configuration.id))
    try store.transaction { transaction in
      try transaction.insert(
        Card(kind: .text, body: "stays local", createdAt: .now)
      )
    }
    #expect(try store.pendingMutationCount() == 1)

    do {
      try await stack.sendChanges()
      Issue.record("transport must remain suspended until account policy resolves")
    } catch let error as CloudDataTransportOperationError {
      #expect(error == .accountChangeRequiresResolution(accountChange))
    }
  }

  @MainActor
  private func makeStack(
    location: CloudDataStoreLocation,
    rootURL: URL? = nil
  ) throws -> CloudKitDataStack {
    let rootURL = rootURL ?? temporaryDirectoryURL()
    let schema = try CloudDataSchema(
      replayGeneration: 1,
      models: [Card.self, Attachment.self, StringIdentityModel.self]
    )
    let configuration = CloudDataStoreConfiguration(
      id: .init(rawValue: "primary"),
      location: location,
      remoteZone: .init(
        databaseScope: .private,
        zoneID: .init(zoneName: "fixture-zone")
      )
    )
    return try CloudKitDataStack(
      schema: schema,
      stores: CloudDataStoreDirectory(
        knownStores: [configuration],
        engineStateDirectoryURL: rootURL.appendingPathComponent("engine-state")
      ),
      transport: .offline
    )
  }

  private func temporaryDirectoryURL() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent("CloudKitDataStackTests")
      .appendingPathComponent(UUID().uuidString)
  }

  private func cloudRecordID(recordName: String) -> CKRecord.ID {
    CKRecord.ID(
      recordName: recordName,
      zoneID: CKRecordZone.ID(
        zoneName: "fixture-zone",
        ownerName: CKCurrentUserDefaultName
      )
    )
  }
}
