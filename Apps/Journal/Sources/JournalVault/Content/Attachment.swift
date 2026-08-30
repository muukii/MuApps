import CloudKitData
import Foundation
import SwiftData

/// A logical file-backed attachment owned by a `Card`.
///
/// Concrete files live in `AttachmentResource` rows under the same vault
/// boundary. Keeping bytes out of the store means rows and files have separate
/// lifecycles: a row can arrive from CloudKit before its `CKAsset` file has
/// been written locally. `AttachmentResource.localFileRevision` changes when a
/// resource file lands so views can retry through SwiftData observation.
///
/// The public model connections are SwiftData relationships. Their raw
/// CloudKit record names stay beside them so an attachment can arrive before
/// either target and be repaired later without exposing sync ordering to app
/// UI.
@Model
@CloudSynced(recordType: "Attachment", zoneDomain: "vault")
public final class Attachment {

  @Attribute(.unique)
  @CloudRecordName
  public var id: UUID

  /// Owning card once the local graph has been repaired.
  @Relationship
  public var card: Card? = nil

  /// Stable CloudKit record name used to resolve `card`.
  ///
  /// This is intentionally module-private: app UI should traverse `card` /
  /// `Card.attachments` instead of depending on transport-shaped foreign keys.
  @CloudRelationship(
    "cardID",
    target: Card.self,
    local: \Attachment.card,
    requirement: .eventuallyRequired
  )
  var cardRecordName: String

  /// Raw modality string as stored and synced; see `Card.kindRawValue` for why
  /// this is a string. Read through `kind`.
  @CloudField("kind")
  public var kindRawValue: String

  /// Size of the on-disk file in bytes, recorded at attach time.
  ///
  /// This remains as a denormalized primary-resource summary while media moves
  /// to `AttachmentResource`.
  @CloudField("byteSize")
  public var byteSize: Int

  /// Primary resource used by list and detail rendering once repaired.
  ///
  /// Every media attachment has a primary resource. Additional resources can
  /// represent paired media such as a Live Photo movie without changing the
  /// attachment's logical identity.
  @Relationship
  public var primaryResource: AttachmentResource? = nil

  /// Stable CloudKit record name used to resolve `primaryResource`.
  ///
  /// The wire relationship remains required even though the local target is
  /// temporarily optional while CloudKit records arrive out of order.
  @CloudRelationship(
    "primaryResourceID",
    target: AttachmentResource.self,
    local: \Attachment.primaryResource,
    requirement: .eventuallyRequired
  )
  var primaryResourceRecordName: String

  @CloudField("createdAt")
  public var createdAt: Date

  /// Concrete file resources that make up this logical attachment.
  @Relationship(deleteRule: .cascade, inverse: \AttachmentResource.attachment)
  public var resources: [AttachmentResource] = []

  public init(
    id: UUID = UUID(),
    cardID: UUID,
    kind: Kind = .photo,
    byteSize: Int = 0,
    primaryResourceID: UUID,
    createdAt: Date = Date()
  ) {
    self.id = id
    self.cardRecordName = cardID.uuidString
    self.kindRawValue = kind.rawValue
    self.byteSize = byteSize
    self.primaryResourceRecordName = primaryResourceID.uuidString
    self.createdAt = createdAt
  }
}

// MARK: - Relationships

extension Attachment {

  /// Parsed repair identity for the required card relationship.
  var cardReferenceID: UUID? {
    UUID(uuidString: cardRecordName)
  }

  /// Parsed repair identity for the required primary-resource relationship.
  var primaryResourceReferenceID: UUID? {
    UUID(uuidString: primaryResourceRecordName)
  }

  /// Stable id of the owning card.
  ///
  /// Reads from the repaired relationship when available and falls back to the
  /// sync reference while imports are still out of order.
  public var cardID: UUID {
    if let card {
      return card.id
    }
    guard let cardReferenceID else {
      preconditionFailure("Attachment.cardRecordName must contain a UUID")
    }
    return cardReferenceID
  }

  /// Stable id of the primary resource used by renderers.
  public var primaryResourceID: UUID {
    if let primaryResource {
      return primaryResource.id
    }
    guard let primaryResourceReferenceID else {
      preconditionFailure("Attachment.primaryResourceRecordName must contain a UUID")
    }
    return primaryResourceReferenceID
  }

  func setCardReferenceID(_ id: UUID) {
    cardRecordName = id.uuidString
    if card?.id != id {
      card = nil
    }
  }

  func connect(to card: Card) {
    cardRecordName = card.id.uuidString
    self.card = card
  }

  func setPrimaryResourceReferenceID(_ id: UUID) {
    primaryResourceRecordName = id.uuidString
    if primaryResource?.id != id {
      primaryResource = nil
    }
  }

  func connect(primaryResource: AttachmentResource) {
    primaryResourceRecordName = primaryResource.id.uuidString
    self.primaryResource = primaryResource
  }
}

// MARK: - Kind

extension Attachment {

  /// The modality behind an attachment, which determines how its resources are
  /// interpreted (file -> original bytes, photo -> still image, Live Photo ->
  /// still + paired movie, video -> movie, audio -> m4a, suggestion -> authored
  /// JSON plus optional copied media, doodle / bauhaus -> encoded JSON). Raw
  /// values are stable CloudKit payload values.
  public enum Kind: String, Codable, Sendable, CaseIterable, Hashable {
    /// A generic imported file whose primary resource has the `.file` role.
    case file

    case photo
    case video
    case livePhoto
    case audio
    case suggestion
    case doodle
    case bauhaus

    /// A kind this build does not recognize — synced from a newer app version.
    case unknown
  }

  /// Typed view over `kindRawValue`. Unrecognized raw values read as `.unknown`.
  public var kind: Kind {
    get { Kind(rawValue: kindRawValue) ?? .unknown }
    set { kindRawValue = newValue.rawValue }
  }
}
