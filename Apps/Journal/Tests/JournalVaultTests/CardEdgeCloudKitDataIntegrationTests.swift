import CloudKitData
import Foundation
import SwiftData
import Testing
import TypedIdentifier

@testable import JournalVault

/// Generated mapping and out-of-order repair coverage for CardEdge.
@Suite(.serialized)
struct CardEdgeCloudKitDataIntegrationTests {

  @Test
  func generatedDescriptorDeclaresBothRecordNameRelationships() throws {
    let schema = try CloudDataSchema(
      models: [
        Card.self,
        CardEdge.self,
        JournalVault.Attachment.self,
        AttachmentResource.self,
      ]
    )
    let descriptor = CardEdge.cloudModelRegistration.descriptor

    #expect(schema.registrations.count == 4)
    #expect(schema.zoneDomain == "vault")
    #expect(descriptor.recordType == VaultRecordType.cardEdge.rawValue)
    #expect(descriptor.recordNameKind == .uuid)
    #expect(
      descriptor.fields == [
        .init(key: "sortIndex", kind: .int, isOptional: false),
        .init(key: "layout", kind: .data, isOptional: true),
        .init(key: "createdAt", kind: .date, isOptional: false),
        .init(key: "updatedAt", kind: .date, isOptional: false),
      ]
    )
    #expect(
      descriptor.relationships == [
        .init(
          key: "cardID",
          targetModelType: Card.self,
          localPropertyName: "card",
          storage: .recordName,
          requirement: .eventuallyRequired,
          isOptional: false
        ),
        .init(
          key: "parentEdgeID",
          targetModelType: CardEdge.self,
          localPropertyName: "parent",
          storage: .recordName,
          requirement: .optional,
          isOptional: true
        ),
      ]
    )
    #expect(descriptor.assets.isEmpty)
  }

  @Test
  func generatedSnapshotExcludesLocalDeletionState() throws {
    let edgeID = UUID()
    let cardID = UUID()
    let parentEdgeID = UUID()
    let createdAt = Date(timeIntervalSince1970: 1_800_000_000)
    let updatedAt = Date(timeIntervalSince1970: 1_800_000_060)
    let layout = Data([0x01, 0x02, 0x03])
    let edge = CardEdge(
      id: .init(edgeID),
      cardID: .init(cardID),
      parentEdgeID: .init(parentEdgeID),
      sortIndex: 7,
      layout: layout,
      createdAt: createdAt,
      updatedAt: updatedAt,
      deletedAt: Date(timeIntervalSince1970: 1_800_000_120)
    )

    let snapshot = try CardEdge.cloudModelRegistration.makeSnapshot(from: edge)

    #expect(snapshot.recordName == edgeID.uuidString)
    #expect(snapshot.fields["cardID"] == .string(cardID.uuidString))
    #expect(snapshot.fields["parentEdgeID"] == .string(parentEdgeID.uuidString))
    #expect(snapshot.fields["sortIndex"] == .int(7))
    #expect(snapshot.fields["layout"] == .data(layout))
    #expect(snapshot.fields["createdAt"] == .date(createdAt))
    #expect(snapshot.fields["updatedAt"] == .date(updatedAt))
    #expect(snapshot.fields["deletedAt"] == nil)
  }

  @Test
  func generatedMaterializationPersistsUnresolvedRelationshipIdentities() throws {
    let edgeID = UUID()
    let cardID = UUID()
    let parentEdgeID = UUID()
    let snapshot = makeSnapshot(
      edgeID: edgeID,
      cardID: cardID,
      parentEdgeID: parentEdgeID
    )

    let edge = try #require(
      try CardEdge.cloudModelRegistration.materialize(snapshot) as? CardEdge
    )
    #expect(edge.cardID == Card.TypedID(cardID))
    #expect(edge.parentEdgeID == CardEdge.TypedID(parentEdgeID))
    #expect(edge.card == nil)
    #expect(edge.parent == nil)
    #expect(edge.deletedAt == nil)

    let context = try makeContext()
    context.insert(edge)
    try context.save()

    let fetched = try #require(
      try CardEdge.cloudModelRegistration.fetch(
        recordName: edgeID.uuidString,
        in: context
      ) as? CardEdge
    )
    #expect(fetched.cardID == Card.TypedID(cardID))
    #expect(fetched.parentEdgeID == CardEdge.TypedID(parentEdgeID))
  }

  @Test
  func generatedOperationsRepairCardAndParentAfterTargetsArrive() throws {
    let card = Card(kind: .text, body: "late target")
    let parent = CardEdge(cardID: card.typedID)
    let child = try #require(
      try CardEdge.cloudModelRegistration.materialize(
        makeSnapshot(
          edgeID: UUID(),
          cardID: card.id,
          parentEdgeID: parent.id
        )
      ) as? CardEdge
    )
    let cardRelationship = try relationship("cardID")
    let parentRelationship = try relationship("parentEdgeID")

    #expect(try cardRelationship.targetRecordName(from: child) == card.id.uuidString)
    #expect(try parentRelationship.targetRecordName(from: child) == parent.id.uuidString)

    let context = try makeContext()
    context.insert(child)
    parent.connect(to: card)
    context.insert(parent)
    try context.save()

    try cardRelationship.assignTarget(card, to: child)
    try parentRelationship.assignTarget(parent, to: child)
    try context.save()

    #expect(child.card?.id == card.id)
    #expect(child.parent?.id == parent.id)
    #expect(parent.children.contains { $0.id == child.id })
  }

  private func makeSnapshot(
    edgeID: UUID,
    cardID: UUID,
    parentEdgeID: UUID
  ) -> CloudRecordSnapshot {
    CloudRecordSnapshot(
      recordName: edgeID.uuidString,
      fields: [
        "cardID": .string(cardID.uuidString),
        "parentEdgeID": .string(parentEdgeID.uuidString),
        "sortIndex": .int(3),
        "layout": .data(Data([0x0A])),
        "createdAt": .date(Date(timeIntervalSince1970: 1_810_000_000)),
        "updatedAt": .date(Date(timeIntervalSince1970: 1_810_000_060)),
      ]
    )
  }

  private func relationship(_ key: String) throws -> CloudRelationshipRegistration {
    try #require(
      CardEdge.cloudModelRegistration.relationships.first {
        $0.descriptor.key == key
      }
    )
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
