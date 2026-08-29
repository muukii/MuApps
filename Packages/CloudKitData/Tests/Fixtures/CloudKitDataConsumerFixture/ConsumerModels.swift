import CloudKitData
import Foundation
import SwiftData

/// A domain value computed from synchronized primitive storage.
public struct Coordinate: Sendable, Equatable {
  public let latitude: Double
  public let longitude: Double

  public init(latitude: Double, longitude: Double) {
    self.latitude = latitude
    self.longitude = longitude
  }
}

/// A local relationship model included in the same SwiftData model list.
@Model
public final class Attachment {
  public var name: String
  public var card: Card?

  public init(name: String, card: Card? = nil) {
    self.name = name
    self.card = card
  }
}

/// An application-owned model that exercises every Phase 1 primitive.
@Model
@CloudSynced(recordType: "Card")
public final class Card {
  @Attribute(.unique)
  @CloudRecordName
  public private(set) var id: UUID

  @CloudField("kind")
  public private(set) var kindRawValue: String

  @CloudField("body")
  public var body: String

  @CloudField("createdAt")
  public var createdAt: Date

  @CloudField("score")
  public var score: Double?

  @CloudField("isPinned")
  public var isPinned: Bool

  @CloudField("revision")
  public var revision: Int

  @CloudField("byteSize")
  public var byteSize: Int64

  @CloudField("payload")
  public var payload: Data?

  @CloudField("locationLatitude")
  public var locationLatitude: Double?

  @CloudField("locationLongitude")
  public var locationLongitude: Double?

  @CloudLocal
  public var localDraft: String = ""

  @Transient
  public var transientCache: String = "cold"

  @Relationship(deleteRule: .cascade, inverse: \Attachment.card)
  public var attachments: [Attachment] = []

  public var kind: Kind {
    get { Kind(rawValue: kindRawValue) ?? .unknown }
    set { kindRawValue = newValue.rawValue }
  }

  public var location: Coordinate? {
    get {
      guard let locationLatitude, let locationLongitude else { return nil }
      return Coordinate(
        latitude: locationLatitude,
        longitude: locationLongitude
      )
    }
    set {
      locationLatitude = newValue?.latitude
      locationLongitude = newValue?.longitude
    }
  }

  public init(
    id: UUID = UUID(),
    kind: Kind,
    body: String,
    createdAt: Date,
    score: Double? = nil,
    isPinned: Bool = false,
    revision: Int = 0,
    byteSize: Int64 = 0,
    payload: Data? = nil,
    location: Coordinate? = nil
  ) {
    self.id = id
    self.kindRawValue = kind.rawValue
    self.body = body
    self.createdAt = createdAt
    self.score = score
    self.isPinned = isPinned
    self.revision = revision
    self.byteSize = byteSize
    self.payload = payload
    self.locationLatitude = location?.latitude
    self.locationLongitude = location?.longitude
  }

  public enum Kind: String, Sendable {
    case text
    case todo
    case unknown
  }
}

/// A reversed-annotation-order fixture with a String record identity.
@CloudSynced(recordType: "StringIdentity")
@Model
public final class StringIdentityModel {
  @CloudRecordName
  public var recordName: String

  @CloudField("value")
  public var value: String

  public init(recordName: String, value: String) {
    self.recordName = recordName
    self.value = value
  }
}

/// A fixture used to verify duplicate record-type rejection.
@Model
@CloudSynced(recordType: "Card")
public final class DuplicateCardRecordTypeModel {
  @CloudRecordName
  public var id: UUID

  @CloudField("value")
  public var value: String

  public init(id: UUID = UUID(), value: String) {
    self.id = id
    self.value = value
  }
}
