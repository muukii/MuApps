import CloudKitData
import CloudKitDataStack
import Foundation
import SwiftData
import Testing

@testable import JournalVault

/// Generated mapping coverage for logical attachments and concrete resources.
@Suite(.serialized)
struct AttachmentCloudKitDataIntegrationTests {

  @Test
  func generatedDescriptorsDeclareRelationshipsFieldsAndAssetSlot() throws {
    let schema = try CloudDataSchema(models: syncedModels)
    let attachment = JournalVault.Attachment.cloudModelRegistration.descriptor
    let resource = AttachmentResource.cloudModelRegistration.descriptor

    #expect(schema.registrations.count == 4)
    #expect(schema.zoneDomain == "vault")
    #expect(attachment.recordType == VaultRecordType.attachment.rawValue)
    #expect(attachment.recordNameKind == .uuid)
    #expect(
      attachment.fields == [
        .init(key: "kind", kind: .string, isOptional: false),
        .init(key: "byteSize", kind: .int, isOptional: false),
        .init(key: "createdAt", kind: .date, isOptional: false),
      ]
    )
    #expect(
      attachment.relationships == [
        .init(
          key: "cardID",
          targetModelType: Card.self,
          localPropertyName: "card",
          storage: .recordName,
          requirement: .eventuallyRequired,
          isOptional: false
        ),
        .init(
          key: "primaryResourceID",
          targetModelType: AttachmentResource.self,
          localPropertyName: "primaryResource",
          storage: .recordName,
          requirement: .eventuallyRequired,
          isOptional: false
        ),
      ]
    )
    #expect(attachment.assets.isEmpty)

    #expect(resource.recordType == VaultRecordType.attachmentResource.rawValue)
    #expect(resource.recordNameKind == .uuid)
    #expect(
      resource.fields == [
        .init(key: "role", kind: .string, isOptional: false),
        .init(key: "byteSize", kind: .int, isOptional: false),
        .init(key: "contentType", kind: .string, isOptional: true),
        .init(key: "pixelWidth", kind: .int, isOptional: true),
        .init(key: "pixelHeight", kind: .int, isOptional: true),
        .init(key: "duration", kind: .double, isOptional: true),
        .init(key: "waveformData", kind: .data, isOptional: true),
        .init(key: "isHDR", kind: .bool, isOptional: false),
        .init(key: "createdAt", kind: .date, isOptional: false),
      ]
    )
    #expect(
      resource.relationships == [
        .init(
          key: "attachmentID",
          targetModelType: JournalVault.Attachment.self,
          localPropertyName: "attachment",
          storage: .recordName,
          requirement: .eventuallyRequired,
          isOptional: false
        )
      ]
    )
    #expect(resource.assets == [.init(key: "file", propertyName: "fileAsset")])
  }

  @Test
  func generatedSnapshotsContainPrimitivesButNotLocalOrAssetState() throws {
    let attachmentID = UUID()
    let cardID = UUID()
    let resourceID = UUID()
    let createdAt = Date(timeIntervalSince1970: 1_840_000_000)
    let attachment = JournalVault.Attachment(
      id: attachmentID,
      cardID: cardID,
      kind: .livePhoto,
      byteSize: 12_345,
      primaryResourceID: resourceID,
      createdAt: createdAt
    )
    let waveform = Data([0x01, 0x02, 0x03])
    let resource = AttachmentResource(
      id: resourceID,
      attachmentID: attachmentID,
      role: .pairedVideo,
      byteSize: 54_321,
      contentType: "video/quicktime",
      pixelWidth: 1_920,
      pixelHeight: 1_080,
      duration: 4.25,
      waveformData: waveform,
      isHDR: true,
      colorSpaceName: "ITU_R_2020",
      localFileRevision: 7,
      createdAt: createdAt
    )

    let attachmentSnapshot = try JournalVault.Attachment.cloudModelRegistration.makeSnapshot(
      from: attachment
    )
    let resourceSnapshot = try AttachmentResource.cloudModelRegistration.makeSnapshot(
      from: resource
    )

    #expect(attachmentSnapshot.recordName == attachmentID.uuidString)
    #expect(attachmentSnapshot.fields["cardID"] == .string(cardID.uuidString))
    #expect(
      attachmentSnapshot.fields["kind"]
        == .string(JournalVault.Attachment.Kind.livePhoto.rawValue)
    )
    #expect(attachmentSnapshot.fields["byteSize"] == .int(12_345))
    #expect(attachmentSnapshot.fields["primaryResourceID"] == .string(resourceID.uuidString))
    #expect(attachmentSnapshot.fields["createdAt"] == .date(createdAt))

    #expect(resourceSnapshot.recordName == resourceID.uuidString)
    #expect(resourceSnapshot.fields["attachmentID"] == .string(attachmentID.uuidString))
    #expect(
      resourceSnapshot.fields["role"] == .string(AttachmentResource.Role.pairedVideo.rawValue))
    #expect(resourceSnapshot.fields["byteSize"] == .int(54_321))
    #expect(resourceSnapshot.fields["waveformData"] == .data(waveform))
    #expect(resourceSnapshot.fields["isHDR"] == .bool(true))
    #expect(resource.colorSpaceName == "ITU_R_2020")
    #expect(resourceSnapshot.fields["colorSpaceName"] == nil)
    #expect(resourceSnapshot.fields["file"] == nil)
    #expect(resourceSnapshot.fields["localFileRevision"] == nil)
  }

  @Test
  func generatedMaterializationPersistsUnresolvedIdentitiesAndAssetSlot() throws {
    let attachmentID = UUID()
    let cardID = UUID()
    let resourceID = UUID()
    let attachment = try materializeAttachment(
      id: attachmentID,
      cardID: cardID,
      primaryResourceID: resourceID
    )
    let resource = try materializeResource(
      id: resourceID,
      attachmentID: attachmentID
    )

    #expect(attachment.cardID == cardID)
    #expect(attachment.primaryResourceID == resourceID)
    #expect(attachment.card == nil)
    #expect(attachment.primaryResource == nil)
    #expect(resource.attachmentID == attachmentID)
    #expect(resource.attachment == nil)
    #expect(resource.localFileRevision == 0)
    #expect(resource.fileAsset.localIdentifier == "\(resourceID.uuidString)/file")

    let asset = try #require(
      AttachmentResource.cloudModelRegistration.asset(
        matching: \AttachmentResource.fileAsset
      )
    )
    #expect(asset.descriptor.key == "file")
    #expect(try asset.slot(from: resource) == resource.fileAsset)

    let context = try makeContext()
    context.insert(attachment)
    context.insert(resource)
    try context.save()
    #expect(
      try AttachmentResource.cloudModelRegistration.fetch(
        recordName: resourceID.uuidString,
        in: context
      ) is AttachmentResource
    )
  }

  @Test
  func generatedOperationsRepairAllThreeToOneRelationships() throws {
    let card = Card(kind: .photo, body: "late targets")
    let attachment = try materializeAttachment(
      id: UUID(),
      cardID: card.id,
      primaryResourceID: UUID()
    )
    let resource = try materializeResource(
      id: attachment.primaryResourceID,
      attachmentID: attachment.id
    )
    let cardRelationship = try relationship(
      "cardID",
      in: JournalVault.Attachment.cloudModelRegistration.relationships
    )
    let primaryResourceRelationship = try relationship(
      "primaryResourceID",
      in: JournalVault.Attachment.cloudModelRegistration.relationships
    )
    let owningAttachmentRelationship = try relationship(
      "attachmentID",
      in: AttachmentResource.cloudModelRegistration.relationships
    )

    let context = try makeContext()
    context.insert(card)
    context.insert(attachment)
    context.insert(resource)
    try context.save()

    try cardRelationship.assignTarget(card, to: attachment)
    try primaryResourceRelationship.assignTarget(resource, to: attachment)
    try owningAttachmentRelationship.assignTarget(attachment, to: resource)
    try context.save()

    #expect(attachment.card?.id == card.id)
    #expect(attachment.primaryResource?.id == resource.id)
    #expect(resource.attachment?.id == attachment.id)
    #expect(card.attachments.contains { $0.id == attachment.id })
    #expect(attachment.resources.contains { $0.id == resource.id })
  }

  @Test
  @MainActor
  func incomingAssetAtomicallyReplacesTheFileWithoutCreatingOutboxWork() throws {
    let layout = makeTemporaryLayout()
    defer { try? FileManager.default.removeItem(at: layout.rootDirectoryURL) }
    let vaultID = VaultID()
    try layout.ensureRootDirectories()
    try layout.ensureVaultDirectories(for: vaultID)

    let resolver = VaultCloudDataStoreResolver(layout: layout)
    let configuration = VaultCloudDataStackSupport.ownedConfiguration(
      for: vaultID,
      layout: layout
    )
    let stack = try CloudKitDataStack(
      schema: VaultDataSchema.makeCloudDataSchema(),
      stores: CloudDataStoreDirectory(
        knownStores: [configuration],
        engineStateDirectoryURL: layout.syncStateDirectoryURL
      ),
      transport: .offline,
      assetStore: VaultCloudDataStackSupport.assetStore(resolver: resolver),
      storePolicy: VaultCloudDataStackSupport.storePolicy(layout: layout)
    )
    resolver.connect(to: stack)
    let store = try #require(stack.store(for: configuration.id))
    let attachmentID = UUID()
    let resource = AttachmentResource(
      attachmentID: attachmentID,
      role: .originalImage,
      byteSize: 3,
      contentType: "image/jpeg"
    )
    try store.transaction { transaction in
      try transaction.insert(resource)
    }
    let pendingMutationCount = try store.pendingMutationCount()

    let destinationURL = layout.mediaDirectoryURL(for: vaultID)
      .appending(path: resource.fileName, directoryHint: .notDirectory)
    let staleURL = layout.mediaDirectoryURL(for: vaultID)
      .appending(path: "\(resource.id.uuidString).old", directoryHint: .notDirectory)
    let packageURL = layout.rootDirectoryURL
      .appending(path: "incoming-package-file", directoryHint: .notDirectory)
    try Data("old".utf8).write(to: destinationURL)
    try Data("stale".utf8).write(to: staleURL)
    try Data("new".utf8).write(to: packageURL)

    try resolver.installIncoming(
      CloudDataAssetReference(
        storeID: configuration.id,
        recordType: VaultRecordType.attachmentResource.rawValue,
        recordName: resource.id.uuidString,
        fieldKey: "file",
        localIdentifier: resource.fileAsset.localIdentifier
      ),
      action: .replace(packageFileURL: packageURL)
    )

    #expect(try Data(contentsOf: destinationURL) == Data("new".utf8))
    #expect(FileManager.default.fileExists(atPath: staleURL.path) == false)
    #expect(try store.pendingMutationCount() == pendingMutationCount)
    let localFileRevision = try store.transactionWithFreshContext { transaction in
      try #require(
        transaction.modelContext.fetch(FetchDescriptor<AttachmentResource>())
          .first { $0.id == resource.id }
      ).localFileRevision
    }
    #expect(localFileRevision == 1)
  }

  private var syncedModels: [any PersistentModel.Type] {
    [Card.self, CardEdge.self, JournalVault.Attachment.self, AttachmentResource.self]
  }

  private func materializeAttachment(
    id: UUID,
    cardID: UUID,
    primaryResourceID: UUID
  ) throws -> JournalVault.Attachment {
    try #require(
      try JournalVault.Attachment.cloudModelRegistration.materialize(
        CloudRecordSnapshot(
          recordName: id.uuidString,
          fields: [
            "cardID": .string(cardID.uuidString),
            "kind": .string(JournalVault.Attachment.Kind.photo.rawValue),
            "byteSize": .int(3),
            "primaryResourceID": .string(primaryResourceID.uuidString),
            "createdAt": .date(Date(timeIntervalSince1970: 1_860_000_000)),
          ]
        )
      ) as? JournalVault.Attachment
    )
  }

  private func materializeResource(
    id: UUID,
    attachmentID: UUID
  ) throws -> AttachmentResource {
    try #require(
      try AttachmentResource.cloudModelRegistration.materialize(
        CloudRecordSnapshot(
          recordName: id.uuidString,
          fields: [
            "attachmentID": .string(attachmentID.uuidString),
            "role": .string(AttachmentResource.Role.originalImage.rawValue),
            "byteSize": .int(3),
            "isHDR": .bool(false),
            "createdAt": .date(Date(timeIntervalSince1970: 1_860_000_000)),
          ]
        )
      ) as? AttachmentResource
    )
  }

  private func relationship(
    _ key: String,
    in registrations: [CloudRelationshipRegistration]
  ) throws -> CloudRelationshipRegistration {
    try #require(registrations.first { $0.descriptor.key == key })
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
