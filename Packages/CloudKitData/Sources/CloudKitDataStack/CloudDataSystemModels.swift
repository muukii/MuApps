import Foundation
import SwiftData

/// A library-owned durable outbox row stored beside application models.
@Model
final class CloudDataPendingMutation {
  /// CloudKit record names are unique within a zone, independently of type.
  @Attribute(.unique)
  var recordName: String

  var recordType: String
  var kindRawValue: String
  var enqueuedAt: Date
  var stagedAt: Date?
  var latestErrorCategoryRawValue: String?
  var latestErrorMessage: String?
  var latestErrorAt: Date?

  init(
    recordName: String,
    recordType: String,
    kind: CloudDataMutationKind,
    enqueuedAt: Date = .now,
    stagedAt: Date? = nil
  ) {
    self.recordName = recordName
    self.recordType = recordType
    self.kindRawValue = kind.rawValue
    self.enqueuedAt = enqueuedAt
    self.stagedAt = stagedAt
  }

  var kind: CloudDataMutationKind? {
    get { CloudDataMutationKind(rawValue: kindRawValue) }
    set { kindRawValue = newValue?.rawValue ?? kindRawValue }
  }
}

/// Archived CloudKit system fields for one last-accepted server record.
@Model
final class CloudDataSyncMetadata {
  @Attribute(.unique)
  var recordName: String

  var recordType: String
  var systemFieldsData: Data
  var acceptedAt: Date

  init(
    recordName: String,
    recordType: String,
    systemFieldsData: Data,
    acceptedAt: Date = .now
  ) {
    self.recordName = recordName
    self.recordType = recordType
    self.systemFieldsData = systemFieldsData
    self.acceptedAt = acceptedAt
  }
}

enum CloudDataMutationKind: String, Sendable, Hashable {
  case save
  case delete
}

struct CloudDataStoreMetrics: Sendable, Hashable {
  let pendingCount: Int
  let stagedCount: Int
}

enum CloudDataSystemSchema {
  static let modelTypes: [any PersistentModel.Type] = [
    CloudDataPendingMutation.self,
    CloudDataSyncMetadata.self,
  ]
}
