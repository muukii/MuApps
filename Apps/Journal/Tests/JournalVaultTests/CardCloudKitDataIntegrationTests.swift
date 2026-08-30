import CloudKitData
import Foundation
import SwiftData
import Testing
import TypedIdentifier

@testable import JournalVault

/// Generated mapping coverage for Tinycurve's app-owned Card model.
@Suite(.serialized)
struct CardCloudKitDataIntegrationTests {

  @Test
  func generatedDescriptorUsesOnlySharedNativePrimitives() throws {
    let schema = try CloudDataSchema(
      models: [
        Card.self,
        CardEdge.self,
        JournalVault.Attachment.self,
        AttachmentResource.self,
      ]
    )
    let descriptor = Card.cloudModelRegistration.descriptor

    #expect(schema.registrations.count == 4)
    #expect(schema.registration(forRecordType: VaultRecordType.card.rawValue) != nil)
    #expect(schema.zoneDomain == "vault")
    #expect(descriptor.recordType == VaultRecordType.card.rawValue)
    #expect(descriptor.recordNameKind == .uuid)
    #expect(
      descriptor.fields == [
        .init(key: "kind", kind: .string, isOptional: false),
        .init(key: "body", kind: .string, isOptional: false),
        .init(key: "completedAt", kind: .date, isOptional: true),
        .init(key: "createdAt", kind: .date, isOptional: false),
        .init(key: "updatedAt", kind: .date, isOptional: false),
        .init(key: "locationLatitude", kind: .double, isOptional: true),
        .init(key: "locationLongitude", kind: .double, isOptional: true),
      ]
    )
    #expect(descriptor.relationships.isEmpty)
    #expect(descriptor.assets.isEmpty)
  }

  @Test
  func generatedSnapshotIncludesEveryPrimitiveAndComputedCoordinateBacking() throws {
    let id = UUID()
    let completedAt = Date(timeIntervalSince1970: 1_760_000_030)
    let createdAt = Date(timeIntervalSince1970: 1_760_000_000)
    let updatedAt = Date(timeIntervalSince1970: 1_760_000_060)
    let location = Coordinate(latitude: 59.3293, longitude: 18.0686)
    let card = Card(
      id: .init(id),
      kind: .todo,
      body: "generated snapshot",
      completedAt: completedAt,
      createdAt: createdAt,
      updatedAt: updatedAt,
      location: location
    )

    let snapshot = try Card.cloudModelRegistration.makeSnapshot(from: card)

    #expect(snapshot.recordName == id.uuidString)
    #expect(snapshot.fields["kind"] == .string(Card.Kind.todo.rawValue))
    #expect(snapshot.fields["body"] == .string("generated snapshot"))
    #expect(snapshot.fields["completedAt"] == .date(completedAt))
    #expect(snapshot.fields["createdAt"] == .date(createdAt))
    #expect(snapshot.fields["updatedAt"] == .date(updatedAt))
    #expect(snapshot.fields["locationLatitude"] == .double(location.latitude))
    #expect(snapshot.fields["locationLongitude"] == .double(location.longitude))
  }

  @Test
  func generatedMaterializationPersistsComputedLocation() throws {
    let id = UUID()
    let snapshot = CloudRecordSnapshot(
      recordName: id.uuidString,
      fields: [
        "kind": .string(Card.Kind.photo.rawValue),
        "body": .string("materialized"),
        "createdAt": .date(Date(timeIntervalSince1970: 1_780_000_000)),
        "updatedAt": .date(Date(timeIntervalSince1970: 1_780_000_060)),
        "locationLatitude": .double(51.5072),
        "locationLongitude": .double(-0.1276),
      ]
    )

    let card = try #require(
      try Card.cloudModelRegistration.materialize(snapshot) as? Card
    )
    #expect(card.id == id)
    #expect(card.kind == .photo)
    #expect(card.location == Coordinate(latitude: 51.5072, longitude: -0.1276))

    let context = try makeContext()
    context.insert(card)
    try context.save()

    let fetched = try #require(
      try Card.cloudModelRegistration.fetch(
        recordName: id.uuidString,
        in: context
      ) as? Card
    )
    #expect(fetched.body == "materialized")
    #expect(fetched.location == Coordinate(latitude: 51.5072, longitude: -0.1276))
  }

  @Test
  func generatedMaterializationDoesNotExposePartialCoordinatePair() throws {
    let snapshot = CloudRecordSnapshot(
      recordName: UUID().uuidString,
      fields: [
        "kind": .string(Card.Kind.text.rawValue),
        "body": .string("partial coordinate"),
        "createdAt": .date(Date(timeIntervalSince1970: 1_790_000_000)),
        "updatedAt": .date(Date(timeIntervalSince1970: 1_790_000_060)),
        "locationLatitude": .double(48.8566),
      ]
    )

    let card = try #require(
      try Card.cloudModelRegistration.materialize(snapshot) as? Card
    )
    #expect(card.locationLatitude == 48.8566)
    #expect(card.locationLongitude == nil)
    #expect(card.location == nil)
  }

  private func makeContext() throws -> ModelContext {
    let configuration = ModelConfiguration(
      schema: VaultContentStore.schema,
      isStoredInMemoryOnly: true,
      cloudKitDatabase: .none
    )
    let container = try ModelContainer(
      for: VaultContentStore.schema,
      configurations: [configuration]
    )
    return ModelContext(container)
  }
}
