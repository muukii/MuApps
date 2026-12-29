import Foundation
import SwiftData

/// Local projection of the server-confirmed creator for one synchronized row.
///
/// CloudKit owns creator identity and the reusable data stack extracts it from
/// accepted records. Tinycurve persists only the opaque account identifier it
/// needs for author presentation; CKRecord system fields remain package-owned.
@Model
public final class VaultRecordAuthor {

  /// Zone-wide CloudKit record identity of the authored model.
  @Attribute(.unique)
  public var recordName: String

  /// Generated record type paired with ``recordName`` for collision checks and
  /// query filtering.
  public var recordType: String

  /// Opaque creator user-record identity supplied by CloudKit.
  public var actorRecordName: String

  /// Time the projection was last confirmed by an import or save acknowledgement.
  public var confirmedAt: Date

  public init(
    recordName: String,
    recordType: String,
    actorRecordName: String,
    confirmedAt: Date = .now
  ) {
    self.recordName = recordName
    self.recordType = recordType
    self.actorRecordName = actorRecordName
    self.confirmedAt = confirmedAt
  }

  /// Domain-facing opaque actor identity used only for equality and share
  /// participant lookup.
  public var actorID: VaultActorID {
    VaultActorID(rawValue: actorRecordName)
  }
}
