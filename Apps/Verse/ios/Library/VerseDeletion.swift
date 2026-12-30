import CloudKitData
import CloudKitDataStack

extension CloudDataTransaction {

  func deleteFromLibrary<Model: CloudSyncedModel>(_ model: Model) throws {
    let name = try Model.cloudModelRegistration.makeSnapshot(from: model).recordName
    try delete(model)
    // A deterministic identity can exist remotely before this device ever stages a save.
    try tombstone(Model.self, recordName: name)
  }

}
