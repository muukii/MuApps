import CloudKitData
import Foundation
import SwiftData

struct CloudDataPendingChange: Sendable, Hashable {
  let recordName: String
  let recordType: String
  let kind: CloudDataMutationKind
  let enqueuedAt: Date
}

struct CloudDataOutgoingRecord: Sendable {
  let recordType: String
  let snapshot: CloudRecordSnapshot
  let systemFieldsData: Data?
}

enum CloudDataRemoteImportOutcome: Sendable, Hashable {
  case inserted
  case merged
  case keptLocalPending
  case absent
}

enum CloudDataStoreRuntimeError: Error, Sendable, Equatable {
  case corruptMutationKind(recordName: String, rawValue: String)
  case unknownRecordType(String)
  case missingModelForPendingSave(recordType: String, recordName: String)
  case pendingSnapshotIdentityMismatch(expected: String, actual: String)
  case recordNameCollision(
    recordName: String,
    existingRecordType: String,
    requestedRecordType: String
  )
}

/// Background SwiftData access for one store's transport work.
actor CloudDataStoreDatabase: ModelActor {
  nonisolated let modelExecutor: any ModelExecutor
  nonisolated let modelContainer: ModelContainer

  private let registry: CloudDataModelRegistry
  private let storeLock: CloudDataStoreLock

  init(
    modelContainer: ModelContainer,
    registry: CloudDataModelRegistry,
    storeLock: CloudDataStoreLock
  ) {
    self.modelContainer = modelContainer
    self.registry = registry
    self.storeLock = storeLock
    let context = ModelContext(modelContainer)
    context.autosaveEnabled = false
    self.modelExecutor = DefaultSerialModelExecutor(modelContext: context)
  }

  /// Returns durable pending work and optionally clears stale pre-crash stages.
  func pendingChanges(resetStaging: Bool) throws -> [CloudDataPendingChange] {
    try storeLock.withLock {
      do {
        var descriptor = FetchDescriptor<CloudDataPendingMutation>(
          sortBy: [
            SortDescriptor(\.enqueuedAt),
            SortDescriptor(\.recordName),
          ]
        )
        descriptor.includePendingChanges = true
        let mutations = try modelContext.fetch(descriptor)
        var result: [CloudDataPendingChange] = []
        result.reserveCapacity(mutations.count)

        for mutation in mutations {
          guard let kind = mutation.kind else {
            throw CloudDataStoreRuntimeError.corruptMutationKind(
              recordName: mutation.recordName,
              rawValue: mutation.kindRawValue
            )
          }
          if resetStaging {
            mutation.stagedAt = nil
          }
          result.append(
            CloudDataPendingChange(
              recordName: mutation.recordName,
              recordType: mutation.recordType,
              kind: kind,
              enqueuedAt: mutation.enqueuedAt
            )
          )
        }
        if resetStaging, mutations.isEmpty == false {
          try modelContext.save()
        }
        return result
      } catch {
        if resetStaging {
          modelContext.rollback()
        }
        throw error
      }
    }
  }

  func pendingChange(recordName: String) throws -> CloudDataPendingChange? {
    try storeLock.withLock {
      guard let mutation = try fetchPending(recordName: recordName) else { return nil }
      guard let kind = mutation.kind else {
        throw CloudDataStoreRuntimeError.corruptMutationKind(
          recordName: mutation.recordName,
          rawValue: mutation.kindRawValue
        )
      }
      return CloudDataPendingChange(
        recordName: mutation.recordName,
        recordType: mutation.recordType,
        kind: kind,
        enqueuedAt: mutation.enqueuedAt
      )
    }
  }

  /// Rebuilds the current payload and marks exactly that save as staged.
  func prepareOutgoingSave(
    recordName: String,
    stagedAt: Date = .now
  ) throws -> CloudDataOutgoingRecord? {
    try storeLock.withLock {
      do {
        guard let pending = try fetchPending(recordName: recordName) else { return nil }
        guard pending.kind == .save else { return nil }
        guard let registration = registry.registrationsByRecordType[pending.recordType] else {
          throw CloudDataStoreRuntimeError.unknownRecordType(pending.recordType)
        }
        guard
          let model = try registration.fetch(
            recordName: recordName,
            in: modelContext
          )
        else {
          throw CloudDataStoreRuntimeError.missingModelForPendingSave(
            recordType: pending.recordType,
            recordName: recordName
          )
        }

        let snapshot = try registration.makeSnapshot(from: model)
        guard snapshot.recordName == recordName else {
          throw CloudDataStoreRuntimeError.pendingSnapshotIdentityMismatch(
            expected: recordName,
            actual: snapshot.recordName
          )
        }
        let metadata = try fetchMetadata(recordName: recordName)
        if let metadata {
          try validateRecordType(
            metadata.recordType,
            requestedRecordType: pending.recordType,
            recordName: recordName
          )
        }
        pending.stagedAt = stagedAt
        pending.latestErrorCategoryRawValue = nil
        pending.latestErrorMessage = nil
        pending.latestErrorAt = nil
        try modelContext.save()

        return CloudDataOutgoingRecord(
          recordType: pending.recordType,
          snapshot: snapshot,
          systemFieldsData: metadata?.systemFieldsData
        )
      } catch {
        modelContext.rollback()
        throw error
      }
    }
  }

  /// Marks a delete only when it is actually selected for an outgoing batch.
  func stageDelete(recordName: String, at date: Date = .now) throws -> Bool {
    try storeLock.withLock {
      do {
        guard
          let pending = try fetchPending(recordName: recordName),
          pending.kind == .delete
        else {
          return false
        }
        pending.stagedAt = date
        pending.latestErrorCategoryRawValue = nil
        pending.latestErrorMessage = nil
        pending.latestErrorAt = nil
        try modelContext.save()
        return true
      } catch {
        modelContext.rollback()
        throw error
      }
    }
  }

  /// Applies a fetched scalar record without producing a local outbox echo.
  func applyRemoteSave(
    recordType: String,
    snapshot: CloudRecordSnapshot,
    systemFieldsData: Data,
    acceptedAt: Date = .now
  ) throws -> CloudDataRemoteImportOutcome {
    try storeLock.withLock {
      do {
        guard let registration = registry.registrationsByRecordType[recordType] else {
          throw CloudDataStoreRuntimeError.unknownRecordType(recordType)
        }
        let pending = try fetchPending(recordName: snapshot.recordName)
        if let pending {
          try validateRecordType(
            pending.recordType,
            requestedRecordType: recordType,
            recordName: snapshot.recordName
          )
        }
        try upsertMetadata(
          recordType: recordType,
          recordName: snapshot.recordName,
          systemFieldsData: systemFieldsData,
          acceptedAt: acceptedAt
        )

        if pending != nil {
          // The generic scalar policy is record-level local-pending-wins. The
          // accepted server shell still advances so the retry has its tag.
          try modelContext.save()
          return .keptLocalPending
        }

        if let existing = try registration.fetch(
          recordName: snapshot.recordName,
          in: modelContext
        ) {
          try registration.apply(snapshot, to: existing)
          try modelContext.save()
          return .merged
        }

        let model = try registration.materialize(snapshot)
        modelContext.insert(model)
        try modelContext.save()
        return .inserted
      } catch {
        modelContext.rollback()
        throw error
      }
    }
  }

  /// Applies a remote tombstone unless local durable work explicitly recreates it.
  func applyRemoteDelete(
    recordType: String,
    recordName: String
  ) throws -> CloudDataRemoteImportOutcome {
    try storeLock.withLock {
      do {
        guard let registration = registry.registrationsByRecordType[recordType] else {
          throw CloudDataStoreRuntimeError.unknownRecordType(recordType)
        }
        let pending = try fetchPending(recordName: recordName)
        if let pending {
          try validateRecordType(
            pending.recordType,
            requestedRecordType: recordType,
            recordName: recordName
          )
        }
        if let metadata = try fetchMetadata(recordName: recordName) {
          try validateRecordType(
            metadata.recordType,
            requestedRecordType: recordType,
            recordName: recordName
          )
          modelContext.delete(metadata)
        }

        if pending != nil {
          try modelContext.save()
          return .keptLocalPending
        }

        guard let model = try registration.fetch(recordName: recordName, in: modelContext) else {
          try modelContext.save()
          return .absent
        }
        modelContext.delete(model)
        try modelContext.save()
        return .merged
      } catch {
        modelContext.rollback()
        throw error
      }
    }
  }

  /// Commits server metadata and consumes only the exact staged save revision.
  func acknowledgeSavedRecord(
    recordType: String,
    recordName: String,
    systemFieldsData: Data,
    acceptedAt: Date = .now
  ) throws -> CloudDataStoreMetrics {
    try storeLock.withLock {
      do {
        try upsertMetadata(
          recordType: recordType,
          recordName: recordName,
          systemFieldsData: systemFieldsData,
          acceptedAt: acceptedAt
        )
        if let pending = try fetchPending(recordName: recordName) {
          try validateRecordType(
            pending.recordType,
            requestedRecordType: recordType,
            recordName: recordName
          )
          if pending.kind == .save,
            let stagedAt = pending.stagedAt,
            pending.enqueuedAt <= stagedAt
          {
            modelContext.delete(pending)
          }
        }
        let metrics = try metricsUnlocked()
        try modelContext.save()
        return metrics
      } catch {
        modelContext.rollback()
        throw error
      }
    }
  }

  /// Consumes only a staged delete and removes its obsolete system-field shell.
  func acknowledgeDeletedRecord(
    recordName: String
  ) throws -> CloudDataStoreMetrics {
    try storeLock.withLock {
      do {
        if let pending = try fetchPending(recordName: recordName),
          pending.kind == .delete,
          let stagedAt = pending.stagedAt,
          pending.enqueuedAt <= stagedAt
        {
          modelContext.delete(pending)
        }
        if let metadata = try fetchMetadata(recordName: recordName) {
          modelContext.delete(metadata)
        }
        let metrics = try metricsUnlocked()
        try modelContext.save()
        return metrics
      } catch {
        modelContext.rollback()
        throw error
      }
    }
  }

  func forgetMetadata(recordName: String) throws {
    try storeLock.withLock {
      do {
        if let metadata = try fetchMetadata(recordName: recordName) {
          modelContext.delete(metadata)
          try modelContext.save()
        }
      } catch {
        modelContext.rollback()
        throw error
      }
    }
  }

  func recordPendingFailure(
    recordName: String,
    error: CloudDataErrorSummary
  ) throws {
    try storeLock.withLock {
      do {
        guard let pending = try fetchPending(recordName: recordName) else { return }
        pending.latestErrorCategoryRawValue = error.category.rawValue
        pending.latestErrorMessage = error.message
        pending.latestErrorAt = error.occurredAt
        try modelContext.save()
      } catch {
        modelContext.rollback()
        throw error
      }
    }
  }

  func metrics() throws -> CloudDataStoreMetrics {
    try storeLock.withLock {
      try metricsUnlocked()
    }
  }

  private func metricsUnlocked() throws -> CloudDataStoreMetrics {
    var descriptor = FetchDescriptor<CloudDataPendingMutation>()
    descriptor.includePendingChanges = true
    let mutations = try modelContext.fetch(descriptor)
    return CloudDataStoreMetrics(
      pendingCount: mutations.count,
      stagedCount: mutations.count { $0.stagedAt != nil }
    )
  }

  private func upsertMetadata(
    recordType: String,
    recordName: String,
    systemFieldsData: Data,
    acceptedAt: Date
  ) throws {
    if let metadata = try fetchMetadata(recordName: recordName) {
      try validateRecordType(
        metadata.recordType,
        requestedRecordType: recordType,
        recordName: recordName
      )
      metadata.systemFieldsData = systemFieldsData
      metadata.acceptedAt = acceptedAt
    } else {
      modelContext.insert(
        CloudDataSyncMetadata(
          recordName: recordName,
          recordType: recordType,
          systemFieldsData: systemFieldsData,
          acceptedAt: acceptedAt
        )
      )
    }
  }

  private func validateRecordType(
    _ existingRecordType: String,
    requestedRecordType: String,
    recordName: String
  ) throws {
    guard existingRecordType != requestedRecordType else { return }
    throw CloudDataStoreRuntimeError.recordNameCollision(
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
