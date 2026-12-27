import CloudKit
import CloudKitDataStack
import Foundation
import OSLog
import SwiftData

/// Tinycurve's product-policy layer around the reusable integrated data stack.
///
/// `CloudKitDataStack` owns CKSyncEngine, generated record mapping, durable
/// outbox state, relationship repair scheduling, and asset transfer retries.
/// This actor keeps only behavior that is specific to a collaborative Vault:
/// lightweight launch discovery, zone-wide sharing, notification Pulse setup,
/// Activity retention, catalog projection, and Shared with You readiness.
public actor CloudKitDataVaultSyncEngine: VaultSyncEngine {

  private let stack: CloudKitDataStack
  private let layout: VaultStoreLayout
  private let catalog: VaultCatalogStore
  private let registry: VaultStoreRegistry
  private let container: CKContainer
  private let log = Logger(subsystem: "app.muukii.journal", category: "VaultSync")

  private var didStart = false
  private var isClosed = false
  private var foregroundSyncTasks: [VaultID: Task<Void, Never>] = [:]
  private var backgroundFetchTask: Task<Void, Never>?

  private let activityRetentionGeneration = VaultActivityRetentionGeneration()
  private lazy var activityRetentionCoordinator = VaultActivityRetentionCoordinator {
    [weak self] zone, generation in
    await self?.performActivityRetention(for: zone, generation: generation)
  }

  private var completedFetchScopes = Set<CloudDataDatabaseScope>()
  private var pulseSchemaUnavailableScopes = Set<CloudDataDatabaseScope>()
  private var pendingPulseReconciliationScopes = Set<CloudDataDatabaseScope>()
  private var pulseReconciliationTask: Task<Void, Never>?

  @MainActor
  init(
    stack: CloudKitDataStack,
    layout: VaultStoreLayout,
    catalog: VaultCatalogStore,
    registry: VaultStoreRegistry,
    container: CKContainer = CKContainer(identifier: VaultCloudKitContainer.identifier)
  ) {
    self.stack = stack
    self.layout = layout
    self.catalog = catalog
    self.registry = registry
    self.container = container
  }

  // MARK: - VaultSyncEngine

  public func shutdown() async {
    isClosed = true
    activityRetentionGeneration.invalidate()
    pendingPulseReconciliationScopes.removeAll()
    let tasks = Array(foregroundSyncTasks.values)
      + [backgroundFetchTask, pulseReconciliationTask].compactMap { $0 }
    for task in tasks { task.cancel() }
    await activityRetentionCoordinator.shutdown()
    for task in tasks { await task.value }
  }

  public func start() async {
    guard !isClosed, didStart == false else { return }
    didStart = true

    do {
      try layout.ensureRootDirectories()
      await stack.start()
    } catch {
      log.error("cannot start integrated vault stack: \(error)")
    }
  }

  public func resolveInitialVaultAvailability() async -> VaultInitialAvailabilityResolution {
    await start()

    do {
      switch try await stack.currentAccountIdentifierLookup() {
      case .available:
        try await discoverInitialVaultAvailability()
        scheduleBackgroundFetch()
        return .resolvedWithCloudKit

      case .signedOut:
        return .resolvedWithoutICloud("No iCloud account is signed in.")

      case .restricted:
        return .resolvedWithoutICloud(
          "iCloud access is restricted for this account or device."
        )

      case .temporarilyUnavailable:
        return .resolvedWithDeferredCloudKit(
          "Could not determine iCloud account status."
        )
      }
    } catch is CancellationError {
      return .unresolved("Initial iCloud recovery was cancelled.")
    } catch {
      return .resolvedWithDeferredCloudKit(error.localizedDescription)
    }
  }

  public func activate(_ vaultID: VaultID) async {
    await start()
    guard await ensureStoreOpen(for: vaultID) else {
      log.error("activate for unknown vault \(vaultID.uuidString, privacy: .public)")
      return
    }

    await stack.rescanPendingChanges()
    scheduleForegroundSync(for: vaultID)
  }

  public func rescanPendingChanges() async {
    await start()
    await stack.rescanPendingChanges()
    do {
      try await stack.sendChanges()
    } catch {
      log.error("send rescanned Vault changes failed: \(error)")
    }

    for scope in completedFetchScopes {
      schedulePulseReconciliation(scope)
    }
  }

  public func prepareShare(for vaultID: VaultID) async throws -> VaultSharePreparation {
    await start()
    guard let descriptor = await descriptor(for: vaultID) else {
      throw VaultSharePreparationError.vaultNotFound(vaultID)
    }
    guard descriptor.ownership == .owned else {
      throw VaultSharePreparationError.participantVault(vaultID)
    }
    guard await ensureStoreOpen(for: descriptor) else {
      throw VaultSharePreparationError.vaultNotFound(vaultID)
    }

    let database = container.privateCloudDatabase
    _ = try await database.save(CKRecordZone(zoneID: descriptor.zoneID))
    await stack.rescanPendingChanges()

    let share: CKShare
    if let existing = try await fetchZoneWideShare(
      zoneID: descriptor.zoneID,
      database: database
    ) {
      share = existing
    } else {
      let created = CKShare(recordZoneID: descriptor.zoneID)
      created[CKShare.SystemFieldKey.title] = descriptor.title
      created.publicPermission = .none
      guard let saved = try await database.save(created) as? CKShare else {
        throw VaultSharePreparationError.shareRecordTypeMismatch
      }
      share = saved
    }

    await applyFetchedShareSummary(share, descriptor: descriptor)
    return VaultSharePreparation(share: share, container: container)
  }

  public func existingShare(for vaultID: VaultID) async throws -> CKShare? {
    await start()
    guard let descriptor = await descriptor(for: vaultID) else {
      throw VaultSharePreparationError.vaultNotFound(vaultID)
    }

    let share = try await fetchZoneWideShare(
      zoneID: descriptor.zoneID,
      database: cloudDatabase(for: descriptor)
    )
    if let share {
      await applyFetchedShareSummary(share, descriptor: descriptor)
    } else if descriptor.ownership == .owned {
      await clearShareSummary(for: descriptor)
    }
    return share
  }

  public func currentUserActorIDLookup() async -> VaultCurrentUserActorIDLookup {
    await start()
    do {
      switch try await stack.currentAccountIdentifierLookup() {
      case .available(let identifier):
        return .available(VaultActorID(rawValue: identifier.rawValue))
      case .signedOut:
        return .signedOut
      case .restricted, .temporarilyUnavailable:
        return .temporarilyUnavailable
      }
    } catch {
      return .temporarilyUnavailable
    }
  }

  public func acceptShare(metadata: CKShare.Metadata) async throws -> VaultShareAcceptance {
    await start()
    let acceptedShare = try await acceptSingleShare(metadata: metadata)
    let vaultID = VaultID(zoneName: acceptedShare.recordID.zoneID.zoneName)

    do {
      try await stack.fetchChanges()
    } catch {
      throw VaultShareAcceptanceError.acceptFailed(error.localizedDescription)
    }

    if let vaultID, let descriptor = await descriptor(for: vaultID) {
      await applyFetchedShareSummary(acceptedShare, descriptor: descriptor)
    }
    return VaultShareAcceptance(share: acceptedShare, vaultID: vaultID)
  }

  public func deleteVault(_ descriptor: VaultDescriptor) async throws {
    await start()
    guard let current = await self.descriptor(for: descriptor.vaultID) else {
      throw VaultDeletionError.vaultNotFound(descriptor.vaultID)
    }
    guard await ensureStoreOpen(for: current) else {
      throw VaultDeletionError.vaultNotFound(descriptor.vaultID)
    }

    do {
      try await stack.deleteRemoteZone(
        for: VaultCloudDataStackSupport.storeID(for: current.vaultID)
      )
    } catch let error as CloudDataTransportOperationError {
      switch error {
      case .offline, .notStarted, .accountChangeRequiresResolution:
        throw VaultDeletionError.cloudKitUnavailable
      case .failed(let summary):
        throw VaultDeletionError.deleteFailed(summary.message)
      }
    } catch {
      throw VaultDeletionError.deleteFailed(error.localizedDescription)
    }
  }

  public func cloudRecordCounts(for vaultID: VaultID) async throws -> VaultRecordCountSnapshot {
    guard let descriptor = await descriptor(for: vaultID) else {
      throw VaultRecordCountError.vaultNotFound(vaultID)
    }

    let remoteCounts = try await stack.remoteRecordCounts(
      in: VaultCloudDataStackSupport.remoteZone(for: descriptor)
    )
    var countsByRecordType: [VaultRecordType: Int] = [:]
    var otherRecordCount = 0
    for (rawRecordType, count) in remoteCounts.countsByRecordType {
      if let recordType = VaultRecordType(rawValue: rawRecordType) {
        countsByRecordType[recordType, default: 0] += count
      } else {
        otherRecordCount += count
      }
    }

    return VaultRecordCountSnapshot(
      countsByRecordType: countsByRecordType,
      otherRecordCount: otherRecordCount
    )
  }

  // MARK: - Package events

  func handle(_ event: CloudDataTransportEvent) async {
    guard !isClosed else { return }
    switch event {
    case .importedRecord(
      let storeID,
      _,
      let recordType,
      let recordName,
      let creatorRecordName
    ):
      await applyServerAuthor(
        storeID: storeID,
        recordType: recordType,
        recordName: recordName,
        creatorRecordName: creatorRecordName
      )
      if recordType == VaultRecordType.vaultInfo.rawValue {
        await applyImportedVaultInfo(storeID: storeID)
      }
      await noteVaultSynced(storeID: storeID)

    case .importedDeletion(let storeID, _, _, let recordName):
      await removeServerAuthor(storeID: storeID, recordName: recordName)
      await noteVaultSynced(storeID: storeID)

    case .acknowledgedSave(
      let storeID,
      let remoteZone,
      let recordType,
      let recordName,
      let creatorRecordName
    ):
      await applyServerAuthor(
        storeID: storeID,
        recordType: recordType,
        recordName: recordName,
        creatorRecordName: creatorRecordName
      )

      if recordType == VaultRecordType.activity.rawValue {
        await acknowledgeActivitySave(storeID: storeID, recordName: recordName)
        await scheduleActivityRetention(remoteZone)
      } else if recordType == VaultRecordType.notificationPulse.rawValue {
        pulseSchemaUnavailableScopes.remove(remoteZone.databaseScope)
        schedulePulseReconciliation(remoteZone.databaseScope)
      }

    case .acknowledgedDelete(let storeID, _, let recordName):
      await removeServerAuthor(storeID: storeID, recordName: recordName)

    case .accountChangeRequiresResolution(let change):
      await handleAccountChange(change)

    case .remoteShareChanged(let remoteZone):
      await refreshShareSummary(for: remoteZone)

    case .completedFetch(let databaseScope, let succeeded):
      guard succeeded else { return }
      completedFetchScopes.insert(databaseScope)
      schedulePulseReconciliation(databaseScope)
    }
  }

  /// Invalidates account-scoped work before applying Tinycurve's local-data
  /// policy to one durable package gate.
  private func handleAccountChange(
    _ change: CloudDataAccountChange
  ) async {
    activityRetentionGeneration.invalidate()
    await activityRetentionCoordinator.cancelAll()
    completedFetchScopes.removeAll()
    pulseSchemaUnavailableScopes.removeAll()
    pendingPulseReconciliationScopes.removeAll()
    pulseReconciliationTask?.cancel()
    pulseReconciliationTask = nil
    backgroundFetchTask?.cancel()
    backgroundFetchTask = nil
    for task in foregroundSyncTasks.values {
      task.cancel()
    }
    foregroundSyncTasks.removeAll()

    if case .switchAccounts = change {
      log.notice(
        "retained local Vaults after account switch; transport remains suspended pending explicit migration or deletion policy"
      )
      return
    }

    do {
      try await stack.resumeTransportAfterAccountChange()
      log.notice(
        "resumed integrated transport after account change: \(String(describing: change), privacy: .public)"
      )
    } catch {
      log.error("cannot resume transport after account change: \(error)")
    }
  }

  private func applyServerAuthor(
    storeID: CloudDataStoreID,
    recordType: String,
    recordName: String,
    creatorRecordName: String?
  ) async {
    guard recordType == VaultRecordType.card.rawValue,
      let vaultID = VaultCloudDataStackSupport.vaultID(for: storeID)
    else {
      return
    }

    do {
      let store = try await registry.store(for: vaultID)
      try await store.applyServerAuthor(
        recordType: recordType,
        recordName: recordName,
        actorRecordName: creatorRecordName
      )
    } catch {
      log.error("project record author failed \(recordName, privacy: .public): \(error)")
    }
  }

  private func removeServerAuthor(
    storeID: CloudDataStoreID,
    recordName: String
  ) async {
    guard let vaultID = VaultCloudDataStackSupport.vaultID(for: storeID) else { return }
    do {
      let store = try await registry.store(for: vaultID)
      try await store.removeServerAuthor(recordName: recordName)
    } catch {
      log.error("remove record author failed \(recordName, privacy: .public): \(error)")
    }
  }

  private func applyImportedVaultInfo(storeID: CloudDataStoreID) async {
    guard let vaultID = VaultCloudDataStackSupport.vaultID(for: storeID) else { return }
    do {
      let store = try await registry.store(for: vaultID)
      let snapshot = try await MainActor.run { () -> (String, VaultIcon?)? in
        try store.container.mainContext.fetch(FetchDescriptor<VaultInfo>()).first.map {
          ($0.title, $0.icon)
        }
      }
      guard let snapshot else { return }
      try await catalog.applyImportedVaultInfo(
        vaultID: vaultID,
        title: snapshot.0,
        icon: snapshot.1
      )
    } catch {
      log.error("apply imported VaultInfo failed \(vaultID.uuidString, privacy: .public): \(error)")
    }
  }

  private func noteVaultSynced(storeID: CloudDataStoreID) async {
    guard let vaultID = VaultCloudDataStackSupport.vaultID(for: storeID) else { return }
    do {
      try await catalog.noteVaultSynced(vaultID)
    } catch {
      let vaultIDString = vaultID.uuidString
      log.error("record Vault sync timestamp failed \(vaultIDString, privacy: .public): \(error)")
    }
  }

  private func acknowledgeActivitySave(
    storeID: CloudDataStoreID,
    recordName: String
  ) async {
    guard let vaultID = VaultCloudDataStackSupport.vaultID(for: storeID) else { return }
    do {
      let store = try await registry.store(for: vaultID)
      if try await store.acknowledgeActivitySave(recordName: recordName) {
        registry.notifySharedWithYouNoticeReady(for: vaultID)
      }
    } catch {
      log.error("acknowledge Activity failed \(recordName, privacy: .public): \(error)")
    }
  }

  // MARK: - Initial discovery and routing

  private func discoverInitialVaultAvailability() async throws {
    for remoteZone in try await stack.remoteZones() {
      try Task.checkCancellation()
      guard
        let descriptor = VaultCloudDataStackSupport.descriptor(for: remoteZone)
      else { continue }
      let database = cloudDatabase(for: descriptor)
      try await catalog.materializeRemoteVault(descriptor)
      _ = try await stack.openStore(
        VaultCloudDataStackSupport.configuration(for: descriptor, layout: layout)
      )

      try await applyInitialVaultInfoIfAvailable(
        descriptor: descriptor,
        database: database
      )
      if let current = await self.descriptor(for: descriptor.vaultID) {
        if let share = try await fetchZoneWideShare(
          zoneID: descriptor.zoneID,
          database: database
        ) {
          await applyFetchedShareSummary(share, descriptor: current)
        } else if current.ownership == .owned {
          await clearShareSummary(for: current)
        }
      }
    }
  }

  private func applyInitialVaultInfoIfAvailable(
    descriptor: VaultDescriptor,
    database: CKDatabase
  ) async throws {
    let recordID = CKRecord.ID(
      recordName: descriptor.vaultID.uuidString,
      zoneID: descriptor.zoneID
    )
    do {
      let record = try await database.record(for: recordID)
      guard record.recordType == VaultRecordType.vaultInfo.rawValue else { return }
      let title = record["title"] as? String ?? ""
      let icon = Self.vaultIcon(from: record)
      try await catalog.applyImportedVaultInfo(
        vaultID: descriptor.vaultID,
        title: title,
        icon: icon
      )
    } catch let error as CKError where Self.isUnknownItem(error, for: recordID) {
      log.info(
        "VaultInfo missing during discovery \(descriptor.vaultID.uuidString, privacy: .public)"
      )
    }
  }

  private static func vaultIcon(from record: CKRecord) -> VaultIcon? {
    guard
      let rawKind = record["iconKind"] as? String,
      let kind = VaultIcon.Kind(rawValue: rawKind),
      let value = record["iconValue"] as? String,
      value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    else {
      return nil
    }
    return VaultIcon(kind: kind, value: value)
  }

  private func descriptor(for vaultID: VaultID) async -> VaultDescriptor? {
    try? await catalog.vaultDescriptors().first { $0.vaultID == vaultID }
  }

  private func descriptor(for remoteZone: CloudDataRemoteZone) async -> VaultDescriptor? {
    guard let vaultID = VaultID(zoneName: remoteZone.zoneID.zoneName) else { return nil }
    guard let descriptor = await descriptor(for: vaultID) else { return nil }
    return VaultCloudDataStackSupport.remoteZone(for: descriptor) == remoteZone
      ? descriptor : nil
  }

  private func ensureStoreOpen(for vaultID: VaultID) async -> Bool {
    guard let descriptor = await descriptor(for: vaultID) else { return false }
    return await ensureStoreOpen(for: descriptor)
  }

  private func ensureStoreOpen(for descriptor: VaultDescriptor) async -> Bool {
    do {
      _ = try await stack.openStore(
        VaultCloudDataStackSupport.configuration(for: descriptor, layout: layout)
      )
      return true
    } catch {
      log.error("open integrated Vault store failed: \(error)")
      return false
    }
  }

  // MARK: - Background transport

  private func scheduleBackgroundFetch() {
    guard !isClosed, backgroundFetchTask == nil else { return }
    backgroundFetchTask = Task { await self.runBackgroundFetch() }
  }

  private func runBackgroundFetch() async {
    defer { backgroundFetchTask = nil }
    do {
      try await stack.fetchChanges()
    } catch is CancellationError {
      return
    } catch {
      log.error("background Vault fetch failed: \(error)")
    }
  }

  private func scheduleForegroundSync(for vaultID: VaultID) {
    guard !isClosed, foregroundSyncTasks[vaultID] == nil else { return }
    foregroundSyncTasks[vaultID] = Task {
      await self.runForegroundSync(vaultID: vaultID)
    }
  }

  private func runForegroundSync(vaultID: VaultID) async {
    defer { foregroundSyncTasks[vaultID] = nil }
    do {
      try await stack.fetchChanges()
      try await stack.sendChanges()
    } catch is CancellationError {
      return
    } catch {
      log.error("foreground Vault sync failed \(vaultID.uuidString, privacy: .public): \(error)")
    }
  }

  // MARK: - Zone-wide sharing

  private func fetchZoneWideShare(
    zoneID: CKRecordZone.ID,
    database: CKDatabase
  ) async throws -> CKShare? {
    let recordID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
    do {
      guard let share = try await database.record(for: recordID) as? CKShare else {
        throw VaultSharePreparationError.shareRecordTypeMismatch
      }
      return share
    } catch let error as CKError
      where Self.isUnknownItem(error, for: recordID) || Self.isMissingZone(error)
    {
      return nil
    }
  }

  private func refreshShareSummary(for remoteZone: CloudDataRemoteZone) async {
    guard let descriptor = await descriptor(for: remoteZone) else { return }
    do {
      let share = try await fetchZoneWideShare(
        zoneID: descriptor.zoneID,
        database: cloudDatabase(for: descriptor)
      )
      if let share {
        await applyFetchedShareSummary(share, descriptor: descriptor)
      } else if descriptor.ownership == .owned {
        await clearShareSummary(for: descriptor)
      }
    } catch {
      log.error("refresh Vault share summary failed: \(error)")
    }
  }

  private func applyFetchedShareSummary(
    _ share: CKShare,
    descriptor: VaultDescriptor
  ) async {
    let permission: VaultPermissionSummary
    switch descriptor.ownership {
    case .owned:
      permission = .owner
    case .participant:
      switch share.currentUserParticipant?.permission ?? .readWrite {
      case .readOnly:
        permission = .readOnly
      case .readWrite, .none, .unknown:
        permission = .readWrite
      @unknown default:
        permission = .readWrite
      }
    }

    do {
      try await catalog.applyShareInfo(
        vaultID: descriptor.vaultID,
        isShared: true,
        shareURL: share.url,
        shareRecordName: share.recordID.recordName,
        participantCount: max(1, share.participants.count),
        permission: permission
      )
    } catch {
      log.error("apply Vault share summary failed: \(error)")
    }
  }

  private func clearShareSummary(for descriptor: VaultDescriptor) async {
    do {
      try await catalog.applyShareInfo(
        vaultID: descriptor.vaultID,
        isShared: false,
        shareURL: nil,
        shareRecordName: nil,
        participantCount: 1,
        permission: .owner
      )
    } catch {
      log.error("clear Vault share summary failed: \(error)")
    }
  }

  private func acceptSingleShare(metadata: CKShare.Metadata) async throws -> CKShare {
    do {
      let results = try await container.accept([metadata])
      guard let result = results[metadata] else {
        throw VaultShareAcceptanceError.missingAcceptedShareResult
      }
      switch result {
      case .success(let share):
        return share
      case .failure(let error):
        throw VaultShareAcceptanceError.acceptFailed(error.localizedDescription)
      }
    } catch let error as VaultShareAcceptanceError {
      throw error
    } catch {
      throw VaultShareAcceptanceError.acceptFailed(error.localizedDescription)
    }
  }

  // MARK: - Activity retention

  private func scheduleActivityRetention(_ remoteZone: CloudDataRemoteZone) async {
    guard await descriptor(for: remoteZone) != nil else { return }
    let zone = VaultActivityRetentionZone(
      databaseScope: remoteZone.databaseScope == .shared
        ? .sharedDatabase : .privateDatabase,
      zoneName: remoteZone.zoneID.zoneName,
      ownerName: Self.ownerName(for: remoteZone.zoneID.owner)
    )
    await activityRetentionCoordinator.schedule(
      zone,
      generation: activityRetentionGeneration.capture()
    )
  }

  private func performActivityRetention(
    for zone: VaultActivityRetentionZone,
    generation: UInt64
  ) async {
    guard activityRetentionGeneration.isCurrent(generation) else { return }

    do {
      let candidates = try await VaultActivityRetentionCloudKitQuery(
        database: cloudDatabase(for: zone.cloudKitDatabaseScope)
      ).activityCandidates(in: zone.cloudKitZoneID)
      guard activityRetentionGeneration.isCurrent(generation) else { return }
      let deletions = VaultActivityRetentionPolicy.deletionCandidates(from: candidates)
      guard deletions.isEmpty == false,
        let vaultID = VaultID(zoneName: zone.zoneName),
        let descriptor = await descriptor(for: vaultID),
        descriptor.zoneID == zone.cloudKitZoneID
      else {
        return
      }

      let store = try await registry.store(for: vaultID)
      guard
        try await store.enqueueActivityRetentionDeletes(
          deletions,
          ifCurrent: activityRetentionGeneration,
          generation: generation
        ) == true
      else {
        return
      }
      await stack.rescanPendingChanges()
      try await stack.sendChanges()
    } catch is CancellationError {
      return
    } catch {
      log.error("Activity retention failed: \(error)")
    }
  }

  // MARK: - Visible Pulse subscription

  private func schedulePulseReconciliation(_ scope: CloudDataDatabaseScope) {
    guard !isClosed, completedFetchScopes.contains(scope),
      pulseSchemaUnavailableScopes.contains(scope) == false
    else {
      return
    }
    pendingPulseReconciliationScopes.insert(scope)
    guard pulseReconciliationTask == nil else { return }
    pulseReconciliationTask = Task { await self.runPulseReconciliation() }
  }

  private func runPulseReconciliation() async {
    defer { pulseReconciliationTask = nil }
    while let scope = pendingPulseReconciliationScopes.first {
      pendingPulseReconciliationScopes.remove(scope)
      do {
        let ckScope: CKDatabase.Scope = scope == .shared ? .shared : .private
        let outcome = try await VaultNotificationPulseSubscriptionReconciler(
          store: CloudKitDatabaseSubscriptionStore(database: cloudDatabase(for: ckScope))
        ).reconcile(databaseScope: ckScope)
        if outcome == .schemaUnavailable {
          pulseSchemaUnavailableScopes.insert(scope)
        }
      } catch is CancellationError {
        return
      } catch {
        log.error("Pulse subscription reconciliation failed: \(error)")
      }
    }
  }

  // MARK: - CloudKit projection helpers

  private func cloudDatabase(for descriptor: VaultDescriptor) -> CKDatabase {
    descriptor.ownership == .participant
      ? container.sharedCloudDatabase : container.privateCloudDatabase
  }

  private func cloudDatabase(for scope: CKDatabase.Scope) -> CKDatabase {
    scope == .shared ? container.sharedCloudDatabase : container.privateCloudDatabase
  }

  private static func ownerName(for owner: CloudDataZoneOwner) -> String {
    switch owner {
    case .currentUser:
      CKCurrentUserDefaultName
    case .named(let ownerName):
      ownerName
    }
  }

  private static func isUnknownItem(_ error: CKError, for recordID: CKRecord.ID) -> Bool {
    if error.code == .unknownItem { return true }
    guard error.code == .partialFailure else { return false }
    if let partialErrors = error.userInfo[CKPartialErrorsByItemIDKey]
      as? [CKRecord.ID: any Error],
      let itemError = partialErrors[recordID] as? CKError
    {
      return itemError.code == .unknownItem
    }
    if let partialErrors = error.userInfo[CKPartialErrorsByItemIDKey]
      as? [AnyHashable: any Error],
      let itemError = partialErrors[AnyHashable(recordID)] as? CKError
    {
      return itemError.code == .unknownItem
    }
    return false
  }

  private static func isMissingZone(_ error: CKError) -> Bool {
    switch error.code {
    case .unknownItem, .zoneNotFound, .userDeletedZone:
      return true
    case .partialFailure:
      if let partialErrors = error.userInfo[CKPartialErrorsByItemIDKey]
        as? [AnyHashable: any Error]
      {
        return partialErrors.values.contains {
          guard let error = $0 as? CKError else { return false }
          return isMissingZone(error)
        }
      }
      return false
    default:
      return false
    }
  }
}
