import CloudKitData
import Foundation
import SwiftData
import Testing

@testable import JournalVault

/// Generated mapping coverage for vault metadata, Activity, and Pulse records.
@Suite(.serialized)
struct VaultSystemRecordsCloudKitDataIntegrationTests {

  @Test
  func appSchemaRegistersExactlySevenCloudRecordsAndTwoLocalModels() throws {
    let schema = try VaultDataSchema.makeCloudDataSchema()

    #expect(schema.modelTypes.count == 9)
    #expect(schema.registrations.count == 7)
    #expect(schema.zoneDomain == "vault")
    #expect(schema.replayGeneration == VaultDataSchema.replayGeneration)
    #expect(
      schema.registrations.map { $0.descriptor.recordType } == [
        VaultRecordType.vaultInfo.rawValue,
        VaultRecordType.card.rawValue,
        VaultRecordType.cardEdge.rawValue,
        VaultRecordType.attachment.rawValue,
        VaultRecordType.attachmentResource.rawValue,
        VaultRecordType.activity.rawValue,
        VaultRecordType.notificationPulse.rawValue,
      ]
    )
  }

  @Test
  func generatedDescriptorsPreserveSystemRecordContracts() {
    let info = VaultInfo.cloudModelRegistration.descriptor
    let activity = VaultActivity.cloudModelRegistration.descriptor
    let pulse = VaultNotificationPulse.cloudModelRegistration.descriptor

    #expect(info.recordNameKind == .uuid)
    #expect(
      info.fields == [
        .init(key: "title", kind: .string, isOptional: false),
        .init(key: "iconKind", kind: .string, isOptional: true),
        .init(key: "iconValue", kind: .string, isOptional: true),
        .init(key: "createdAt", kind: .date, isOptional: false),
        .init(key: "updatedAt", kind: .date, isOptional: false),
      ]
    )
    #expect(activity.recordNameKind == .uuid)
    #expect(
      activity.fields == [
        .init(key: "kindRawValue", kind: .string, isOptional: false),
        .init(key: "subjectEdgeID", kind: .string, isOptional: true),
        .init(key: "rootEdgeID", kind: .string, isOptional: true),
        .init(key: "createdAt", kind: .date, isOptional: false),
      ]
    )
    #expect(pulse.recordNameKind == .string)
    #expect(
      pulse.fields == [
        .init(key: "latestActivityRecordName", kind: .string, isOptional: false),
        .init(key: "kindRawValue", kind: .string, isOptional: false),
        .init(key: "updatedAt", kind: .date, isOptional: false),
      ]
    )
    #expect(info.relationships.isEmpty && info.assets.isEmpty)
    #expect(activity.relationships.isEmpty && activity.assets.isEmpty)
    #expect(pulse.relationships.isEmpty && pulse.assets.isEmpty)
  }

  @Test
  func generatedSnapshotsContainEveryDeclaredValue() throws {
    let vaultID = UUID()
    let activityID = UUID()
    let subjectEdgeID = UUID()
    let rootEdgeID = UUID()
    let createdAt = Date(timeIntervalSince1970: 1_870_000_000)
    let updatedAt = Date(timeIntervalSince1970: 1_870_000_060)
    let info = VaultInfo(
      vaultID: vaultID,
      title: "Generated vault",
      icon: .emoji("🧭"),
      createdAt: createdAt,
      updatedAt: updatedAt
    )
    let activity = VaultActivity(
      id: activityID,
      kindRawValue: "futureActivityKind",
      subjectEdgeID: subjectEdgeID,
      rootEdgeID: rootEdgeID,
      createdAt: createdAt
    )
    let pulse = VaultNotificationPulse(
      latestActivityRecordName: activityID.uuidString,
      kind: .unknown("futureActivityKind"),
      updatedAt: updatedAt
    )

    let infoSnapshot = try VaultInfo.cloudModelRegistration.makeSnapshot(from: info)
    let activitySnapshot = try VaultActivity.cloudModelRegistration.makeSnapshot(from: activity)
    let pulseSnapshot = try VaultNotificationPulse.cloudModelRegistration.makeSnapshot(from: pulse)

    #expect(infoSnapshot.recordName == vaultID.uuidString)
    #expect(infoSnapshot.fields["title"] == .string("Generated vault"))
    #expect(infoSnapshot.fields["iconKind"] == .string(VaultIcon.Kind.emoji.rawValue))
    #expect(infoSnapshot.fields["iconValue"] == .string("🧭"))
    #expect(activitySnapshot.recordName == activityID.uuidString)
    #expect(activitySnapshot.fields["kindRawValue"] == .string("futureActivityKind"))
    #expect(activitySnapshot.fields["subjectEdgeID"] == .string(subjectEdgeID.uuidString))
    #expect(activitySnapshot.fields["rootEdgeID"] == .string(rootEdgeID.uuidString))
    #expect(pulseSnapshot.recordName == VaultNotificationPulse.fixedRecordName)
    #expect(pulseSnapshot.fields["latestActivityRecordName"] == .string(activityID.uuidString))
    #expect(pulseSnapshot.fields["kindRawValue"] == .string("futureActivityKind"))
    #expect(pulseSnapshot.fields["updatedAt"] == .date(updatedAt))
  }

  @Test
  func generatedMaterializationPersistsDomainProjectionsInVaultSchema() throws {
    let vaultID = UUID()
    let activityID = UUID()
    let subjectEdgeID = UUID()
    let rootEdgeID = UUID()
    let createdAt = Date(timeIntervalSince1970: 1_880_000_000)
    let updatedAt = Date(timeIntervalSince1970: 1_880_000_060)
    let info = try #require(
      try VaultInfo.cloudModelRegistration.materialize(
        CloudRecordSnapshot(
          recordName: vaultID.uuidString,
          fields: [
            "title": .string("Materialized vault"),
            "iconKind": .string(VaultIcon.Kind.emoji.rawValue),
            "iconValue": .string("🧭"),
            "createdAt": .date(createdAt),
            "updatedAt": .date(updatedAt),
          ]
        )
      ) as? VaultInfo
    )
    let activity = try #require(
      try VaultActivity.cloudModelRegistration.materialize(
        CloudRecordSnapshot(
          recordName: activityID.uuidString,
          fields: [
            "kindRawValue": .string("futureActivityKind"),
            "subjectEdgeID": .string(subjectEdgeID.uuidString),
            "rootEdgeID": .string(rootEdgeID.uuidString),
            "createdAt": .date(createdAt),
          ]
        )
      ) as? VaultActivity
    )
    let pulse = try #require(
      try VaultNotificationPulse.cloudModelRegistration.materialize(
        CloudRecordSnapshot(
          recordName: VaultNotificationPulse.fixedRecordName,
          fields: [
            "latestActivityRecordName": .string(activityID.uuidString),
            "kindRawValue": .string("futureActivityKind"),
            "updatedAt": .date(updatedAt),
          ]
        )
      ) as? VaultNotificationPulse
    )

    let context = try makeContext()
    context.insert(info)
    context.insert(activity)
    context.insert(pulse)
    try context.save()

    #expect(info.icon == .emoji("🧭"))
    #expect(activity.kind == .unknown("futureActivityKind"))
    #expect(activity.subjectEdgeID == subjectEdgeID)
    #expect(activity.rootEdgeID == rootEdgeID)
    #expect(pulse.kind == .unknown("futureActivityKind"))
    #expect(
      try VaultNotificationPulse.cloudModelRegistration.fetch(
        recordName: VaultNotificationPulse.fixedRecordName,
        in: context
      ) is VaultNotificationPulse
    )
  }

  @Test
  func generatedMaterializationRejectsMalformedRequiredShapes() {
    #expect(throws: CloudRecordSnapshotError.invalidRecordName("not-a-uuid")) {
      try VaultActivity.cloudModelRegistration.materialize(
        CloudRecordSnapshot(
          recordName: "not-a-uuid",
          fields: [
            "kindRawValue": .string("contentAdded"),
            "createdAt": .date(.now),
          ]
        )
      )
    }

    #expect(
      throws: CloudRecordSnapshotError.missingOrInvalidField(
        key: "updatedAt",
        expected: .date
      )
    ) {
      try VaultNotificationPulse.cloudModelRegistration.materialize(
        CloudRecordSnapshot(
          recordName: VaultNotificationPulse.fixedRecordName,
          fields: [
            "latestActivityRecordName": .string(UUID().uuidString),
            "kindRawValue": .string("contentAdded"),
          ]
        )
      )
    }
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
