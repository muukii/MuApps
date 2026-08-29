import CloudKitData
import Foundation
import SwiftData

/// Contract violations detected before a local authored transaction commits.
public enum CloudDataTransactionError: Error, Sendable, Equatable {
  /// One authored transaction cannot commit from inside another transaction.
  case nestedTransaction

  /// The model conforms to CloudSyncedModel but is absent from CloudDataSchema.
  case modelNotInSchema(String)

  /// The generated record-name property produced an empty String.
  case emptyRecordName(recordType: String)

  /// Two model types attempted to use the same zone-wide record name.
  case recordNameCollision(
    recordName: String,
    existingRecordType: String,
    requestedRecordType: String
  )
}

/// One explicit authored-write transaction over an application's main context.
///
/// Mutate arbitrary domain models through `modelContext`, then call
/// `synchronize(_:)` for every changed synced model. `insert(_:)` and
/// `delete(_:)` combine the common model operation with its outbox intent.
/// The enclosing `CloudDataStore.transaction` performs exactly one save.
@MainActor
public final class CloudDataTransaction {
  /// The store's actor-isolated main context for domain-specific mutations.
  public let modelContext: ModelContext

  private let registry: CloudDataModelRegistry
  private let now: () -> Date

  init(
    modelContext: ModelContext,
    registry: CloudDataModelRegistry,
    now: @escaping () -> Date
  ) {
    self.modelContext = modelContext
    self.registry = registry
    self.now = now
  }

  /// Inserts a new synchronized model and enqueues its current value for save.
  public func insert<Model: CloudSyncedModel>(_ model: Model) throws {
    modelContext.insert(model)
    try synchronize(model)
  }

  /// Enqueues the current value of an inserted or updated synchronized model.
  public func synchronize<Model: CloudSyncedModel>(_ model: Model) throws {
    guard let registration = registry.registration(for: Model.self) else {
      throw CloudDataTransactionError.modelNotInSchema(String(reflecting: Model.self))
    }
    let snapshot = try registration.makeSnapshot(from: model)
    guard snapshot.recordName.isEmpty == false else {
      throw CloudDataTransactionError.emptyRecordName(
        recordType: registration.descriptor.recordType
      )
    }
    try noteSave(
      recordType: registration.descriptor.recordType,
      recordName: snapshot.recordName
    )
  }

  /// Deletes a synchronized model and durably records its remote tombstone.
  public func delete<Model: CloudSyncedModel>(_ model: Model) throws {
    guard let registration = registry.registration(for: Model.self) else {
      throw CloudDataTransactionError.modelNotInSchema(String(reflecting: Model.self))
    }
    let snapshot = try registration.makeSnapshot(from: model)
    guard snapshot.recordName.isEmpty == false else {
      throw CloudDataTransactionError.emptyRecordName(
        recordType: registration.descriptor.recordType
      )
    }
    try noteDelete(
      recordType: registration.descriptor.recordType,
      recordName: snapshot.recordName
    )
    modelContext.delete(model)
  }

  private func noteSave(recordType: String, recordName: String) throws {
    try validateMetadataRecordType(recordType, recordName: recordName)
    if let pending = try fetchPending(recordName: recordName) {
      try validateRecordType(
        pending.recordType,
        requestedRecordType: recordType,
        recordName: recordName
      )
      pending.recordType = recordType
      pending.kind = .save
      pending.enqueuedAt = now()
      pending.stagedAt = nil
      pending.latestErrorCategoryRawValue = nil
      pending.latestErrorMessage = nil
      pending.latestErrorAt = nil
    } else {
      modelContext.insert(
        CloudDataPendingMutation(
          recordName: recordName,
          recordType: recordType,
          kind: .save,
          enqueuedAt: now()
        )
      )
    }
  }

  private func noteDelete(recordType: String, recordName: String) throws {
    let pending = try fetchPending(recordName: recordName)
    let metadata = try fetchMetadata(recordName: recordName)

    if let pending {
      try validateRecordType(
        pending.recordType,
        requestedRecordType: recordType,
        recordName: recordName
      )
    }
    if let metadata {
      try validateRecordType(
        metadata.recordType,
        requestedRecordType: recordType,
        recordName: recordName
      )
    }

    // A never-staged local insert has no server record to delete.
    if metadata == nil,
      let pending,
      pending.kind == .save,
      pending.stagedAt == nil
    {
      modelContext.delete(pending)
      return
    }

    if let pending {
      pending.kind = .delete
      pending.enqueuedAt = now()
      pending.stagedAt = nil
      pending.latestErrorCategoryRawValue = nil
      pending.latestErrorMessage = nil
      pending.latestErrorAt = nil
    } else {
      modelContext.insert(
        CloudDataPendingMutation(
          recordName: recordName,
          recordType: recordType,
          kind: .delete,
          enqueuedAt: now()
        )
      )
    }
  }

  private func validateMetadataRecordType(
    _ requestedRecordType: String,
    recordName: String
  ) throws {
    guard let metadata = try fetchMetadata(recordName: recordName) else { return }
    try validateRecordType(
      metadata.recordType,
      requestedRecordType: requestedRecordType,
      recordName: recordName
    )
  }

  private func validateRecordType(
    _ existingRecordType: String,
    requestedRecordType: String,
    recordName: String
  ) throws {
    guard existingRecordType != requestedRecordType else { return }
    throw CloudDataTransactionError.recordNameCollision(
      recordName: recordName,
      existingRecordType: existingRecordType,
      requestedRecordType: requestedRecordType
    )
  }

  private func fetchPending(recordName: String) throws -> CloudDataPendingMutation? {
    var descriptor = FetchDescriptor<CloudDataPendingMutation>(
      predicate: #Predicate { $0.recordName == recordName }
    )
    descriptor.fetchLimit = 1
    return try modelContext.fetch(descriptor).first
  }

  private func fetchMetadata(recordName: String) throws -> CloudDataSyncMetadata? {
    var descriptor = FetchDescriptor<CloudDataSyncMetadata>(
      predicate: #Predicate { $0.recordName == recordName }
    )
    descriptor.fetchLimit = 1
    return try modelContext.fetch(descriptor).first
  }
}

/// A stable local store handle returned by `CloudKitDataStack`.
///
/// The same `ModelContainer` instance is retained for the process lifetime.
/// Application-authored synchronized writes must use `transaction`; the stack
/// cannot intercept arbitrary saves performed through another context.
@MainActor
public final class CloudDataStore {
  /// The consumer-defined stable local store identity.
  public let id: CloudDataStoreID

  /// The process-stable container shared by SwiftUI and sync-side contexts.
  public let modelContainer: ModelContainer

  let configuration: CloudDataStoreConfiguration
  let syncDatabase: CloudDataStoreDatabase

  private let registry: CloudDataModelRegistry
  private let storeLock: CloudDataStoreLock
  private var commitHandler: (@MainActor (CloudDataStoreID, CloudDataStoreMetrics) -> Void)?
  private var isPerformingTransaction = false

  init(
    configuration: CloudDataStoreConfiguration,
    modelContainer: ModelContainer,
    registry: CloudDataModelRegistry,
    storeLock: CloudDataStoreLock
  ) {
    self.id = configuration.id
    self.configuration = configuration
    self.modelContainer = modelContainer
    self.registry = registry
    self.storeLock = storeLock
    self.modelContainer.mainContext.autosaveEnabled = false
    self.syncDatabase = CloudDataStoreDatabase(
      modelContainer: modelContainer,
      registry: registry,
      storeLock: storeLock
    )
  }

  /// Performs arbitrary domain changes plus explicit sync intents in one save.
  @discardableResult
  public func transaction<Result>(
    _ operation: (CloudDataTransaction) throws -> Result
  ) throws -> Result {
    guard isPerformingTransaction == false else {
      throw CloudDataTransactionError.nestedTransaction
    }
    isPerformingTransaction = true
    defer { isPerformingTransaction = false }

    return try storeLock.withLock {
      let context = modelContainer.mainContext
      let transaction = CloudDataTransaction(
        modelContext: context,
        registry: registry,
        now: { .now }
      )

      do {
        let result = try operation(transaction)
        let metrics = try Self.metrics(in: context)
        try context.save()
        commitHandler?(id, metrics)
        return result
      } catch {
        context.rollback()
        throw error
      }
    }
  }

  /// Current durable outbox depth, primarily for diagnostics and tests.
  public func pendingMutationCount() throws -> Int {
    try storeLock.withLock {
      try modelContainer.mainContext.fetchCount(
        FetchDescriptor<CloudDataPendingMutation>()
      )
    }
  }

  func currentMetrics() throws -> CloudDataStoreMetrics {
    try storeLock.withLock {
      try Self.metrics(in: modelContainer.mainContext)
    }
  }

  func setCommitHandler(
    _ handler: @escaping @MainActor (CloudDataStoreID, CloudDataStoreMetrics) -> Void
  ) {
    commitHandler = handler
  }

  private static func metrics(in context: ModelContext) throws -> CloudDataStoreMetrics {
    var descriptor = FetchDescriptor<CloudDataPendingMutation>()
    descriptor.includePendingChanges = true
    let mutations = try context.fetch(descriptor)
    return CloudDataStoreMetrics(
      pendingCount: mutations.count,
      stagedCount: mutations.count { $0.stagedAt != nil }
    )
  }
}

/// Serializes authored and sync-side transactions that share one container.
/// Cross-process coordination remains a consumer integration responsibility.
final class CloudDataStoreLock: @unchecked Sendable {
  private let lock = NSRecursiveLock()

  func withLock<Result>(_ operation: () throws -> Result) rethrows -> Result {
    lock.lock()
    defer { lock.unlock() }
    return try operation()
  }
}
