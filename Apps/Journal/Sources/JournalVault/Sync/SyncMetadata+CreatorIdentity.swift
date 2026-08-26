import CloudKit
import Foundation

/// Opaque CloudKit identity for a person who authored a Vault record.
///
/// The raw value is suitable only for identity comparison. Presentation code
/// must resolve it through a Vault's `CKShare` participant identities instead
/// of exposing the CloudKit record name to a person.
public struct VaultActorID: Hashable, RawRepresentable, Sendable {

  public let rawValue: String

  public init(rawValue: String) {
    self.rawValue = rawValue
  }
}

/// Outcome of resolving the active CloudKit account's opaque actor identity.
///
/// The distinction lets presentation state clear an identity after sign-out
/// without discarding a useful cache during a transient CloudKit failure.
public enum VaultCurrentUserActorIDLookup: Equatable, Sendable {
  /// CloudKit returned the current account's user record identity.
  case available(VaultActorID)

  /// No authenticated iCloud account is available for this container.
  case signedOut

  /// CloudKit could not answer yet, so callers may retain a prior value.
  case temporarilyUnavailable
}

extension SyncMetadata {

  /// Returns the server-confirmed creator of this Card record.
  ///
  /// The projection validates the declared type, local record identity, and
  /// Vault zone before exposing the creator. Local pending Cards have no
  /// `SyncMetadata`; corrupt or stale archives deliberately resolve to `nil`.
  public func cardCreatorID(in descriptor: VaultDescriptor) -> VaultActorID? {
    guard let record = VaultRecordMapper.record(fromSystemFields: systemFieldsData) else {
      return nil
    }

    return cardCreatorID(
      in: descriptor,
      decodedRecordType: record.recordType,
      decodedRecordID: record.recordID,
      creatorUserRecordID: record.creatorUserRecordID
    )
  }

  /// Validates decoded fields and maps the read-only creator record identity.
  ///
  /// CloudKit does not let unit tests assign `creatorUserRecordID` to a local
  /// `CKRecord`, so this narrow seam keeps the production archive decoder above
  /// while allowing the server-confirmed mapping path to be tested directly.
  func cardCreatorID(
    in descriptor: VaultDescriptor,
    decodedRecordType: String,
    decodedRecordID: CKRecord.ID,
    creatorUserRecordID: CKRecord.ID?
  ) -> VaultActorID? {
    guard
      recordType == VaultRecordType.card.rawValue,
      decodedRecordType == recordType,
      decodedRecordID.recordName == recordName,
      decodedRecordID.zoneID == descriptor.zoneID,
      let creatorUserRecordID
    else {
      return nil
    }

    return VaultActorID(rawValue: creatorUserRecordID.recordName)
  }
}
