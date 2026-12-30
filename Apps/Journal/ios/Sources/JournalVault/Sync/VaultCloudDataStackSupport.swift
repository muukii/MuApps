import CloudKitData
import CloudKitDataStack
import Foundation
import SwiftData
import TypedIdentifier

/// Tinycurve-owned configuration and policy around the reusable data stack.
///
/// The package owns SwiftData/CloudKit mechanics. This namespace keeps vault
/// routing, logical deletion, immutable Activity, topology, and media paths in
/// the first-party module where those domain rules can evolve independently.
enum VaultCloudDataStackSupport {

  /// Stable package store identity for one vault.
  static func storeID(for vaultID: VaultID) -> CloudDataStoreID {
    CloudDataStoreID(rawValue: vaultID.uuidString)
  }

  /// Resolves a package store identity back to Tinycurve's UUID-backed domain.
  static func vaultID(for storeID: CloudDataStoreID) -> VaultID? {
    UUID(uuidString: storeID.rawValue).map(VaultID.init(rawValue:))
  }

  /// Builds one exact local-file and remote-zone route from catalog metadata.
  static func configuration(
    for descriptor: VaultDescriptor,
    layout: VaultStoreLayout
  ) -> CloudDataStoreConfiguration {
    CloudDataStoreConfiguration(
      id: storeID(for: descriptor.vaultID),
      location: .file(layout.contentStoreURL(for: descriptor.vaultID)),
      remoteZone: remoteZone(for: descriptor)
    )
  }

  /// Route for a newly-authored vault before its catalog descriptor exists.
  static func ownedConfiguration(
    for vaultID: VaultID,
    layout: VaultStoreLayout
  ) -> CloudDataStoreConfiguration {
    configuration(
      for: VaultDescriptor(
        vaultID: vaultID,
        title: "",
        ownership: .owned
      ),
      layout: layout
    )
  }

  static func remoteZone(for descriptor: VaultDescriptor) -> CloudDataRemoteZone {
    let databaseScope: CloudDataDatabaseScope
    let owner: CloudDataZoneOwner
    switch descriptor.ownership {
    case .owned:
      databaseScope = .private
      owner = .currentUser
    case .participant:
      databaseScope = .shared
      owner = .named(descriptor.zoneOwnerName ?? "")
    }
    return CloudDataRemoteZone(
      databaseScope: databaseScope,
      zoneID: CloudDataZoneID(
        zoneName: descriptor.vaultID.zoneName,
        owner: owner
      )
    )
  }

  /// Reconstructs catalog routing for a remote zone discovered by the stack.
  static func descriptor(for remoteZone: CloudDataRemoteZone) -> VaultDescriptor? {
    guard let vaultID = VaultID(zoneName: remoteZone.zoneID.zoneName) else {
      return nil
    }
    switch remoteZone.databaseScope {
    case .private:
      guard remoteZone.zoneID.owner == .currentUser else { return nil }
      return VaultDescriptor(vaultID: vaultID, title: "", ownership: .owned)

    case .shared:
      guard case .named(let ownerName) = remoteZone.zoneID.owner else { return nil }
      return VaultDescriptor(
        vaultID: vaultID,
        title: "",
        ownership: .participant,
        zoneOwnerName: ownerName
      )
    }
  }

  /// Applies Tinycurve's existing import and tombstone semantics around the
  /// generated field/relationship mapper.
  static func storePolicy(layout: VaultStoreLayout) -> CloudDataStorePolicy {
    CloudDataStorePolicy(
      prepareRemoteSave: prepareRemoteSave,
      didApplyRemoteSave: repairImportedDomainState,
      applyRemoteDelete: { context in
        try applyRemoteDelete(context, layout: layout)
      }
    )
  }

  /// Cross-process lock shared with app intents, Share, widgets, and sync work.
  static func coordination(
    for storeID: CloudDataStoreID,
    layout: VaultStoreLayout
  ) -> CloudDataStoreCoordination {
    guard let vaultID = vaultID(for: storeID) else { return .processLocal }
    let coordinator = VaultAuthoredWriteCoordinator(
      lockFileURL: layout.authoredWriteLockFileURL(for: vaultID)
    )
    return CloudDataStoreCoordination { operation in
      try coordinator.withExclusiveAccess(operation)
    }
  }

  /// Applies Tinycurve's pre-release reset-and-refetch policy after SwiftData
  /// rejects an exact vault store.
  ///
  /// The generic package retries only when this method confirms that both the
  /// store identity and file path belong to this layout. Catalog data and
  /// sibling vaults are never included in the reset scope.
  static func recoverLocalStoreOpenFailure(
    _ configuration: CloudDataStoreConfiguration,
    error: CloudDataStackSetupError,
    layout: VaultStoreLayout
  ) throws -> CloudDataLocalStoreOpenRecoveryAction {
    guard
      case .localStoreOpenFailed(let failedStoreID, _) = error,
      failedStoreID == configuration.id,
      let vaultID = vaultID(for: configuration.id),
      case .file(let configuredURL) = configuration.location,
      normalizedFileURL(configuredURL)
        == normalizedFileURL(
          layout.contentStoreURL(for: vaultID)
        )
    else {
      return .decline
    }

    try layout.resetPreReleaseContentStoreForCloudKitRecovery(for: vaultID)
    return .retryAndInvalidateTransportState
  }

  /// Consumer filesystem hooks used by package-owned durable asset transfers.
  static func assetStore(
    resolver: VaultCloudDataStoreResolver
  ) -> CloudDataAssetStore {
    CloudDataAssetStore(
      materializeOutgoing: { reference, destinationURL in
        try await resolver.materializeOutgoing(
          reference,
          at: destinationURL
        )
      },
      installIncoming: { reference, action in
        try await resolver.installIncoming(reference, action: action)
      }
    )
  }

  private static func normalizedFileURL(_ url: URL) -> URL {
    url.standardizedFileURL.resolvingSymlinksInPath()
  }
}

// MARK: - Import policy

extension VaultCloudDataStackSupport {

  private static func prepareRemoteSave(
    _ context: CloudDataRemoteSavePolicyContext
  ) throws -> CloudDataRemoteSaveAction {
    try validateIdentity(context)

    if context.recordType == VaultRecordType.activity.rawValue,
      context.existingModel != nil
    {
      // Activity is immutable history. A later server snapshot may refresh its
      // system fields, but it cannot rewrite the already materialized action.
      return .preserveExisting
    }

    guard
      context.recordType == VaultRecordType.vaultInfo.rawValue,
      let existing = context.existingModel as? VaultInfo
    else {
      return .apply(context.snapshot)
    }

    // Legacy VaultInfo rows predate synchronized icons. If either half of the
    // pair is absent, preserve the complete local pair exactly as the previous
    // mapper did instead of independently clearing optional fields.
    guard
      context.snapshot.fields["iconKind"] == nil
        || context.snapshot.fields["iconValue"] == nil
    else {
      return .apply(context.snapshot)
    }

    var fields = context.snapshot.fields
    fields["iconKind"] = existing.iconKindRawValue.map(CloudFieldValue.string)
    fields["iconValue"] = existing.iconValue.map(CloudFieldValue.string)
    return .apply(
      CloudRecordSnapshot(recordName: context.snapshot.recordName, fields: fields)
    )
  }

  private static func validateIdentity(
    _ context: CloudDataRemoteSavePolicyContext
  ) throws {
    guard let recordType = VaultRecordType(rawValue: context.recordType) else {
      throw VaultCloudDataStorePolicyError.unknownRecordType(context.recordType)
    }

    switch recordType {
    case .vaultInfo:
      guard context.snapshot.recordName == context.storeID.rawValue else {
        throw VaultCloudDataStorePolicyError.invalidRecordName(
          recordType: context.recordType,
          recordName: context.snapshot.recordName
        )
      }
    case .notificationPulse:
      guard context.snapshot.recordName == VaultNotificationPulse.fixedRecordName else {
        throw VaultCloudDataStorePolicyError.invalidRecordName(
          recordType: context.recordType,
          recordName: context.snapshot.recordName
        )
      }
    case .card, .cardEdge, .attachment, .attachmentResource, .activity:
      guard UUID(uuidString: context.snapshot.recordName) != nil else {
        throw VaultCloudDataStorePolicyError.invalidRecordName(
          recordType: context.recordType,
          recordName: context.snapshot.recordName
        )
      }
    }

    let materializedTypes = try materializedRecordTypes(
      recordName: context.snapshot.recordName,
      in: context.modelContext
    )
    guard materializedTypes.allSatisfy({ $0 == recordType }) else {
      throw VaultCloudDataStorePolicyError.recordNameCollision(
        recordName: context.snapshot.recordName
      )
    }
  }

  private static func repairImportedDomainState(
    _ context: CloudDataAppliedRemoteSaveContext
  ) throws {
    if let edge = context.model as? CardEdge {
      // A live server record recreates a placement retained as locally deleted.
      edge.deletedAt = nil
    }
    try repairInvalidCardEdgeCycles(in: context.modelContext)
  }

  private static func repairInvalidCardEdgeCycles(
    in context: ModelContext
  ) throws {
    let edges = try context.fetch(FetchDescriptor<CardEdge>())
    let edgesByID = Dictionary(uniqueKeysWithValues: edges.map { ($0.typedID, $0) })

    for edge in edges where edge.parentEdgeID != nil {
      var visited = Set([edge.typedID])
      var nextParentID = edge.parentEdgeID
      var containsCycle = false

      while let parentID = nextParentID {
        guard visited.insert(parentID).inserted else {
          containsCycle = true
          break
        }
        guard let parent = edgesByID[parentID] else { break }
        nextParentID = parent.parentEdgeID
      }
      if containsCycle {
        edge.setParentEdgeReferenceID(nil)
      }
    }
  }

  private static func materializedRecordTypes(
    recordName: String,
    in context: ModelContext
  ) throws -> Set<VaultRecordType> {
    var result = Set<VaultRecordType>()
    if recordName == VaultNotificationPulse.fixedRecordName,
      try context.fetch(FetchDescriptor<VaultNotificationPulse>()).isEmpty == false
    {
      result.insert(.notificationPulse)
    }
    guard let id = UUID(uuidString: recordName) else { return result }

    if try context.fetch(FetchDescriptor<VaultInfo>()).contains(where: { $0.vaultID == id }) {
      result.insert(.vaultInfo)
    }
    if try context.fetch(FetchDescriptor<Card>()).contains(where: { $0.id == id }) {
      result.insert(.card)
    }
    if try context.fetch(FetchDescriptor<CardEdge>()).contains(where: { $0.id == id }) {
      result.insert(.cardEdge)
    }
    if try context.fetch(FetchDescriptor<Attachment>()).contains(where: { $0.id == id }) {
      result.insert(.attachment)
    }
    if try context.fetch(FetchDescriptor<AttachmentResource>()).contains(where: { $0.id == id }) {
      result.insert(.attachmentResource)
    }
    if try context.fetch(FetchDescriptor<VaultActivity>()).contains(where: { $0.id == id }) {
      result.insert(.activity)
    }
    return result
  }
}

// MARK: - Remote deletion policy

extension VaultCloudDataStackSupport {

  private static func applyRemoteDelete(
    _ policyContext: CloudDataRemoteDeletePolicyContext,
    layout: VaultStoreLayout
  ) throws -> CloudDataRemoteDeleteAction {
    guard
      let recordType = VaultRecordType(rawValue: policyContext.recordType),
      let vaultID = vaultID(for: policyContext.storeID)
    else {
      throw VaultCloudDataStorePolicyError.unknownRecordType(policyContext.recordType)
    }
    let context = policyContext.modelContext

    switch recordType {
    case .vaultInfo:
      guard policyContext.recordName == vaultID.uuidString else {
        throw VaultCloudDataStorePolicyError.invalidRecordName(
          recordType: policyContext.recordType,
          recordName: policyContext.recordName
        )
      }
      if let info = policyContext.existingModel as? VaultInfo {
        context.delete(info)
      }

    case .card:
      let id = try requiredUUID(policyContext)
      try deleteImportedCard(
        id,
        deletedAt: policyContext.observedAt,
        context: context,
        layout: layout,
        vaultID: vaultID
      )

    case .cardEdge:
      let id = try requiredUUID(policyContext)
      try logicallyDeleteEdgeSubtree(
        id,
        deletedAt: policyContext.observedAt,
        context: context
      )

    case .attachment:
      let id = try requiredUUID(policyContext)
      if let attachment = try fetchAttachment(id, in: context) {
        try deleteImportedAttachment(
          attachment,
          context: context,
          layout: layout,
          vaultID: vaultID
        )
      }

    case .attachmentResource:
      let id = try requiredUUID(policyContext)
      if let resource = try fetchResource(id, in: context) {
        try deleteImportedResource(
          resource,
          context: context,
          layout: layout,
          vaultID: vaultID
        )
      }

    case .activity:
      let id = try requiredUUID(policyContext)
      if let activity = policyContext.existingModel as? VaultActivity {
        context.delete(activity)
      }
      for notice in try context.fetch(FetchDescriptor<PendingSharedWithYouNotice>())
      where notice.activityID == id {
        context.delete(notice)
      }

    case .notificationPulse:
      guard policyContext.recordName == VaultNotificationPulse.fixedRecordName else {
        throw VaultCloudDataStorePolicyError.invalidRecordName(
          recordType: policyContext.recordType,
          recordName: policyContext.recordName
        )
      }
      if let pulse = policyContext.existingModel as? VaultNotificationPulse {
        context.delete(pulse)
      }
    }

    // Tinycurve's established policy is remote-deletion-wins, including over a
    // locally pending recreation. Package transport state is discarded only
    // after the domain mutation above succeeds in the same save.
    return .handled(discardPendingMutation: true)
  }

  private static func requiredUUID(
    _ context: CloudDataRemoteDeletePolicyContext
  ) throws -> UUID {
    guard let id = UUID(uuidString: context.recordName) else {
      throw VaultCloudDataStorePolicyError.invalidRecordName(
        recordType: context.recordType,
        recordName: context.recordName
      )
    }
    return id
  }

  private static func logicallyDeleteEdgeSubtree(
    _ edgeID: UUID,
    deletedAt: Date,
    context: ModelContext
  ) throws {
    let allEdges = try context.fetch(FetchDescriptor<CardEdge>())
    guard let root = allEdges.first(where: { $0.id == edgeID }) else { return }

    var childrenByParent: [CardEdge.TypedID: [CardEdge]] = [:]
    for edge in allEdges {
      if let parentEdgeID = edge.parentEdgeID {
        childrenByParent[parentEdgeID, default: []].append(edge)
      }
    }
    var visited = Set<CardEdge.TypedID>()
    var stack = [root]
    while let edge = stack.popLast() {
      guard visited.insert(edge.typedID).inserted else { continue }
      if edge.deletedAt == nil {
        edge.deletedAt = deletedAt
      }
      stack.append(contentsOf: childrenByParent[edge.typedID] ?? [])
    }
  }

  private static func deleteImportedCard(
    _ cardID: UUID,
    deletedAt: Date,
    context: ModelContext,
    layout: VaultStoreLayout,
    vaultID: VaultID
  ) throws {
    let edges = try context.fetch(FetchDescriptor<CardEdge>())
      .filter { $0.cardID.raw == cardID }
    if edges.isEmpty == false {
      for edge in edges {
        try logicallyDeleteEdgeSubtree(edge.id, deletedAt: deletedAt, context: context)
      }
      return
    }

    for attachment in try context.fetch(FetchDescriptor<Attachment>())
    where attachment.cardID == cardID {
      try deleteImportedAttachment(
        attachment,
        context: context,
        layout: layout,
        vaultID: vaultID
      )
    }
    if let card = try context.fetch(FetchDescriptor<Card>()).first(where: { $0.id == cardID }) {
      context.delete(card)
    }
  }

  private static func deleteImportedAttachment(
    _ attachment: Attachment,
    context: ModelContext,
    layout: VaultStoreLayout,
    vaultID: VaultID
  ) throws {
    if try cardIsLogicallyDeleted(attachment.cardID, context: context) {
      return
    }
    let resources = try context.fetch(FetchDescriptor<AttachmentResource>())
      .filter { $0.attachmentID == attachment.id }
    for resource in resources {
      removeLocalResourceFiles(resource.id, layout: layout, vaultID: vaultID)
      context.delete(resource)
    }
    context.delete(attachment)
  }

  private static func deleteImportedResource(
    _ resource: AttachmentResource,
    context: ModelContext,
    layout: VaultStoreLayout,
    vaultID: VaultID
  ) throws {
    if let attachment = try fetchAttachment(resource.attachmentID, in: context) {
      if try cardIsLogicallyDeleted(attachment.cardID, context: context) {
        return
      }
      if attachment.primaryResourceID == resource.id {
        try deleteImportedAttachment(
          attachment,
          context: context,
          layout: layout,
          vaultID: vaultID
        )
        return
      }
    }
    removeLocalResourceFiles(resource.id, layout: layout, vaultID: vaultID)
    context.delete(resource)
  }

  private static func cardIsLogicallyDeleted(
    _ cardID: UUID,
    context: ModelContext
  ) throws -> Bool {
    try context.fetch(FetchDescriptor<CardEdge>()).contains {
      $0.cardID.raw == cardID && $0.deletedAt != nil
    }
  }

  private static func fetchAttachment(
    _ id: UUID,
    in context: ModelContext
  ) throws -> Attachment? {
    try context.fetch(FetchDescriptor<Attachment>()).first { $0.id == id }
  }

  private static func fetchResource(
    _ id: UUID,
    in context: ModelContext
  ) throws -> AttachmentResource? {
    try context.fetch(FetchDescriptor<AttachmentResource>()).first { $0.id == id }
  }

  static func removeLocalResourceFiles(
    _ resourceID: UUID,
    layout: VaultStoreLayout,
    vaultID: VaultID,
    retaining retainedURL: URL? = nil
  ) {
    let directoryURL = layout.mediaDirectoryURL(for: vaultID)
    guard
      let urls = try? FileManager.default.contentsOfDirectory(
        at: directoryURL,
        includingPropertiesForKeys: nil,
        options: [.skipsHiddenFiles]
      )
    else {
      return
    }
    let prefix = resourceID.uuidString
    // Temporary and App Group paths can refer to the same file through
    // different symlink spellings (for example, `/var` and `/private/var`).
    // Compare resolved paths so cleanup never deletes the newly installed
    // resource that the caller asked us to retain.
    let normalizedRetainedURL = retainedURL.map(normalizedFileURL)
    for url in urls
    where
      url.lastPathComponent == prefix
      || url.lastPathComponent.hasPrefix("\(prefix).")
    {
      guard normalizedFileURL(url) != normalizedRetainedURL else { continue }
      try? FileManager.default.removeItem(at: url)
    }
  }
}

enum VaultCloudDataStorePolicyError: Error, Sendable, Equatable {
  case unknownRecordType(String)
  case invalidRecordName(recordType: String, recordName: String)
  case recordNameCollision(recordName: String)
  case storeUnavailable(CloudDataStoreID)
  case attachmentResourceUnavailable(recordName: String)
}

// MARK: - Asset filesystem resolver

/// Late-bound bridge used to construct asset hooks before the stack exists.
///
/// The stack is assigned immediately after initialization. All hook work then
/// returns to the main actor for typed SwiftData access while package-owned
/// transport actors retain responsibility for staging and retry.
@MainActor
final class VaultCloudDataStoreResolver: Sendable {

  private struct ResolvedResource {
    let store: CloudDataStore
    let vaultID: VaultID
    let resourceID: UUID
    let fileName: String
  }

  private weak var stack: CloudKitDataStack?
  private let layout: VaultStoreLayout

  init(layout: VaultStoreLayout) {
    self.layout = layout
  }

  func connect(to stack: CloudKitDataStack) {
    self.stack = stack
  }

  func materializeOutgoing(
    _ reference: CloudDataAssetReference,
    at destinationURL: URL
  ) throws {
    let resolved = try resolveResource(reference)
    let sourceURL = layout.mediaDirectoryURL(for: resolved.vaultID)
      .appending(path: resolved.fileName, directoryHint: .notDirectory)
    try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
  }

  func installIncoming(
    _ reference: CloudDataAssetReference,
    action: CloudDataIncomingAssetAction
  ) throws {
    let resolved = try resolveResource(reference)
    let destinationURL = layout.mediaDirectoryURL(for: resolved.vaultID)
      .appending(path: resolved.fileName, directoryHint: .notDirectory)

    switch action {
    case .replace(let packageFileURL):
      let temporaryURL = destinationURL.deletingLastPathComponent()
        .appending(path: ".incoming-\(UUID().uuidString)", directoryHint: .notDirectory)
      do {
        try FileManager.default.copyItem(at: packageFileURL, to: temporaryURL)
        if FileManager.default.fileExists(atPath: destinationURL.path) {
          _ = try FileManager.default.replaceItemAt(
            destinationURL,
            withItemAt: temporaryURL
          )
        } else {
          try FileManager.default.moveItem(at: temporaryURL, to: destinationURL)
        }
      } catch {
        try? FileManager.default.removeItem(at: temporaryURL)
        throw error
      }
      VaultCloudDataStackSupport.removeLocalResourceFiles(
        resolved.resourceID,
        layout: layout,
        vaultID: resolved.vaultID,
        retaining: destinationURL
      )

    case .remove:
      VaultCloudDataStackSupport.removeLocalResourceFiles(
        resolved.resourceID,
        layout: layout,
        vaultID: resolved.vaultID
      )
    }

    // File availability is local presentation state and intentionally creates
    // no CloudKit outbox entry.
    try resolved.store.transactionWithFreshContext { transaction in
      guard
        let resource = try transaction.modelContext
          .fetch(FetchDescriptor<AttachmentResource>())
          .first(where: { $0.id.uuidString == reference.recordName })
      else {
        return
      }
      resource.noteLocalFileChange()
    }
  }

  private func resolveResource(
    _ reference: CloudDataAssetReference
  ) throws -> ResolvedResource {
    guard let stack, let vaultID = VaultCloudDataStackSupport.vaultID(for: reference.storeID),
      let store = stack.store(for: reference.storeID)
    else {
      throw VaultCloudDataStorePolicyError.storeUnavailable(reference.storeID)
    }

    let context = ModelContext(store.modelContainer)
    context.autosaveEnabled = false
    guard
      let resource = try context.fetch(FetchDescriptor<AttachmentResource>())
        .first(where: { $0.id.uuidString == reference.recordName })
    else {
      throw VaultCloudDataStorePolicyError.attachmentResourceUnavailable(
        recordName: reference.recordName
      )
    }
    // Return value data rather than a SwiftData model tied to this short-lived
    // lookup context. The later filesystem work and fresh-context transaction
    // must not retain or access that detached model instance.
    return ResolvedResource(
      store: store,
      vaultID: vaultID,
      resourceID: resource.id,
      fileName: resource.fileName
    )
  }
}
