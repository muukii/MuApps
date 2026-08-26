import CloudKit
import Foundation
import Testing

@testable import JournalVault

@Suite("Sync metadata creator identity")
struct SyncMetadataCreatorIdentityTests {

  @Test("Maps a validated server creator record ID to an opaque actor ID")
  func mapsServerCreatorIdentity() {
    let descriptor = VaultDescriptor(
      vaultID: VaultID(),
      title: "Test",
      ownership: .owned
    )
    let recordName = UUID().uuidString
    let recordID = CKRecord.ID(
      recordName: recordName,
      zoneID: descriptor.zoneID
    )
    let metadata = SyncMetadata(
      recordName: recordName,
      recordType: VaultRecordType.card.rawValue,
      systemFieldsData: Data()
    )

    #expect(
      metadata.cardCreatorID(
        in: descriptor,
        decodedRecordType: VaultRecordType.card.rawValue,
        decodedRecordID: recordID,
        creatorUserRecordID: CKRecord.ID(recordName: "server-user")
      ) == VaultActorID(rawValue: "server-user")
    )
  }

  @Test("Rejects metadata whose system fields do not match the Card boundary")
  func rejectsMismatchedMetadata() {
    let descriptor = VaultDescriptor(
      vaultID: VaultID(),
      title: "Test",
      ownership: .owned
    )
    let recordName = UUID().uuidString
    let validShape = CKRecord(
      recordType: VaultRecordType.card.rawValue,
      recordID: CKRecord.ID(
        recordName: recordName,
        zoneID: descriptor.zoneID
      )
    )

    let wrongDeclaredType = SyncMetadata(
      recordName: recordName,
      recordType: VaultRecordType.cardEdge.rawValue,
      systemFieldsData: VaultRecordMapper.encodeSystemFields(of: validShape)
    )
    let wrongDeclaredName = SyncMetadata(
      recordName: UUID().uuidString,
      recordType: VaultRecordType.card.rawValue,
      systemFieldsData: VaultRecordMapper.encodeSystemFields(of: validShape)
    )
    let wrongZoneDescriptor = VaultDescriptor(
      vaultID: VaultID(),
      title: "Other",
      ownership: .owned
    )

    #expect(wrongDeclaredType.cardCreatorID(in: descriptor) == nil)
    #expect(wrongDeclaredName.cardCreatorID(in: descriptor) == nil)
    #expect(
      SyncMetadata(
        recordName: recordName,
        recordType: VaultRecordType.card.rawValue,
        systemFieldsData: VaultRecordMapper.encodeSystemFields(of: validShape)
      ).cardCreatorID(in: wrongZoneDescriptor) == nil
    )
  }

  @Test("Treats corrupt fields and a local CKRecord without a server creator as unavailable")
  func rejectsUnavailableCreatorFields() {
    let descriptor = VaultDescriptor(
      vaultID: VaultID(),
      title: "Test",
      ownership: .owned
    )
    let recordName = UUID().uuidString
    let localRecord = CKRecord(
      recordType: VaultRecordType.card.rawValue,
      recordID: CKRecord.ID(
        recordName: recordName,
        zoneID: descriptor.zoneID
      )
    )
    let localMetadata = SyncMetadata(
      recordName: recordName,
      recordType: VaultRecordType.card.rawValue,
      systemFieldsData: VaultRecordMapper.encodeSystemFields(of: localRecord)
    )
    let corruptMetadata = SyncMetadata(
      recordName: recordName,
      recordType: VaultRecordType.card.rawValue,
      systemFieldsData: Data([0x00, 0x01])
    )

    // CloudKit assigns creatorUserRecordID only after a server save.
    #expect(localMetadata.cardCreatorID(in: descriptor) == nil)
    #expect(corruptMetadata.cardCreatorID(in: descriptor) == nil)
  }
}
