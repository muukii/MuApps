import CloudKitData
import Foundation
import SwiftData
import TypedIdentifier

/// Placement of one `Card` in a vault's content tree.
///
/// Root and child placements share this one shape — there is no separate
/// "group" model. A root edge has `parent == nil`; child edges point at a
/// parent edge in the same vault. Relationship repair ids are kept internally
/// so CloudKit can import edges out of order without leaking transport ordering
/// to UI code.
///
/// Domain rules (enforced by `VaultContentStore`, not by the schema and not by
/// CloudKit record hierarchy):
/// - every visible card is referenced by exactly one edge
/// - `parent` may only point at an edge in the same vault
/// - cycles are forbidden
/// - a linear post is a root edge plus children ordered by `sortIndex`
@Model
@CloudSynced(recordType: "CardEdge", zoneDomain: "vault")
public final class CardEdge: TypedIdentifiable {

  /// Raw identifier representation persisted by SwiftData and CloudKit.
  public typealias TypedIdentifierRawValue = UUID

  @Attribute(.unique)
  @CloudRecordName
  public var id: UUID

  /// Type-safe identity of this tree placement.
  ///
  /// This identity must not be substituted for the `Card.TypedID` of the
  /// content placed by this edge.
  public var typedID: TypedID {
    .init(id)
  }

  /// Card placed by this edge once the local graph has been repaired.
  @Relationship
  public var card: Card? = nil

  /// Parent edge for child cards in a post or future spatial tree.
  @Relationship
  public var parent: CardEdge? = nil

  /// Child placements under this edge.
  @Relationship(deleteRule: .cascade, inverse: \CardEdge.parent)
  public var children: [CardEdge] = []

  /// Stable CloudKit record name used to resolve `card`.
  ///
  /// The value stays available while an out-of-order import leaves the local
  /// SwiftData relationship temporarily nil.
  @CloudRelationship(
    "cardID",
    target: Card.self,
    local: \CardEdge.card,
    requirement: .eventuallyRequired
  )
  var cardRecordName: String

  /// Stable CloudKit record name used to resolve `parent`, or nil for a root.
  @CloudRelationship(
    "parentEdgeID",
    target: CardEdge.self,
    local: \CardEdge.parent,
    requirement: .optional
  )
  var parentEdgeRecordName: String?

  /// Order among siblings under the same parent (authored order for posts).
  @CloudField("sortIndex")
  public var sortIndex: Int

  /// Encoded layout metadata for spatial trees (mind-map positions). Shape is
  /// intentionally undecided; linear posts leave it `nil`.
  @CloudField("layout")
  public var layout: Data?

  @CloudField("createdAt")
  public var createdAt: Date

  @CloudField("updatedAt")
  public var updatedAt: Date

  /// Local timestamp at which this placement left the active journal.
  ///
  /// Deleted placements stay attached to their SwiftData context so existing
  /// SwiftUI observers can finish rendering safely and a future trash flow can
  /// restore the subtree. This state is intentionally not exported to
  /// CloudKit; remote record existence remains the synchronization signal.
  @CloudLocal
  public var deletedAt: Date? = nil

  public init(
    id: TypedID = .init(UUID()),
    cardID: Card.TypedID,
    parentEdgeID: TypedID? = nil,
    sortIndex: Int = 0,
    layout: Data? = nil,
    createdAt: Date = Date(),
    updatedAt: Date = Date(),
    deletedAt: Date? = nil
  ) {
    self.id = id.raw
    self.cardRecordName = cardID.raw.uuidString
    self.parentEdgeRecordName = parentEdgeID?.raw.uuidString
    self.sortIndex = sortIndex
    self.layout = layout
    self.createdAt = createdAt
    self.updatedAt = updatedAt
    self.deletedAt = deletedAt
  }
}

// MARK: - Relationships

extension CardEdge {

  /// Parsed repair identity for the required card relationship.
  ///
  /// Authored and imported values use canonical UUID record names. A nil value
  /// therefore represents corrupted persisted input and is
  /// kept separate from the nonoptional domain-facing `cardID` contract.
  var cardReferenceID: UUID? {
    UUID(uuidString: cardRecordName)
  }

  /// Parsed repair identity for the optional parent relationship.
  var parentEdgeReferenceID: UUID? {
    parentEdgeRecordName.flatMap(UUID.init(uuidString:))
  }

  /// Stable id of the placed card.
  ///
  /// Reads from the repaired relationship when available and falls back to the
  /// sync reference while imports are still out of order.
  public var cardID: Card.TypedID {
    if let card {
      return card.typedID
    }
    guard let cardReferenceID else {
      preconditionFailure("CardEdge.cardRecordName must contain a UUID")
    }
    return .init(cardReferenceID)
  }

  /// Stable id of the parent edge, if this edge is currently a child.
  public var parentEdgeID: TypedID? {
    parent?.typedID ?? parentEdgeReferenceID.map(TypedID.init)
  }

  func setCardReferenceID(_ id: Card.TypedID) {
    cardRecordName = id.raw.uuidString
    if card?.typedID != id {
      card = nil
    }
  }

  func connect(to card: Card) {
    cardRecordName = card.typedID.raw.uuidString
    self.card = card
  }

  func setParentEdgeReferenceID(_ id: TypedID?) {
    parentEdgeRecordName = id?.raw.uuidString
    if parent?.typedID != id {
      parent = nil
    }
  }

  func connect(parent: CardEdge?) {
    parentEdgeRecordName = parent?.typedID.raw.uuidString
    self.parent = parent
  }
}
