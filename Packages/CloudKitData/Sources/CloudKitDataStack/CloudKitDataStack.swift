import CloudKitData
import Foundation
import SwiftData

/// The integrated SwiftData + CloudKit composition root.
///
/// Initialization opens every known local store and installs the library's
/// outbox/metadata entities. `start()` independently enables the selected
/// transport; local containers and transactions remain usable in offline,
/// signed-out, and degraded states.
@MainActor
public final class CloudKitDataStack {
  /// The consumer model schema shared by local stores and record adapters.
  public let schema: CloudDataSchema

  /// The UI-facing local/transport read model owned by this stack.
  public let observation: CloudDataSyncObservation

  private let stores: CloudDataStoreDirectory
  private let transport: CloudDataTransportConfiguration
  private let assetStore: CloudDataAssetStore?
  private let registry: CloudDataModelRegistry
  private let combinedSwiftDataSchema: Schema
  private var storesByID: [CloudDataStoreID: CloudDataStore] = [:]
  private var storesByRemoteZone: [CloudDataRemoteZone: CloudDataStore] = [:]
  private var storesByFileURL: [URL: CloudDataStore] = [:]
  private var coordinator: CloudKitTransportCoordinator?
  private var hasStarted = false

  /// Opens known local stores and prepares the selected transport configuration.
  public init(
    schema: CloudDataSchema,
    stores: CloudDataStoreDirectory,
    transport: CloudDataTransportConfiguration,
    assetStore: CloudDataAssetStore? = nil
  ) throws {
    try Self.validate(stores: stores, transport: transport)
    if case .cloudKit = transport.storage,
      schema.registrations.contains(where: { $0.assets.isEmpty == false }),
      assetStore == nil
    {
      throw CloudDataStackSetupError.assetStoreRequired
    }

    self.schema = schema
    self.stores = stores
    self.transport = transport
    self.assetStore = assetStore
    self.registry = CloudDataModelRegistry(schema: schema)
    self.combinedSwiftDataSchema = Schema(
      schema.modelTypes + CloudDataSystemSchema.modelTypes,
      version: schema.version
    )

    let transportScopes = Self.databaseScopes(
      stores: stores,
      transport: transport
    )
    self.observation = CloudDataSyncObservation(
      stores: stores.knownStores,
      transportIsOffline: transport.isOffline,
      databaseScopes: transportScopes
    )

    for configuration in stores.knownStores {
      _ = try openStore(configuration)
    }
  }

  /// Stable IDs for every currently-open local store.
  public var storeIDs: [CloudDataStoreID] {
    storesByID.keys.sorted { $0.rawValue < $1.rawValue }
  }

  /// Returns the process-stable local store handle for an exact ID.
  public func store(for id: CloudDataStoreID) -> CloudDataStore? {
    storesByID[id]
  }

  /// Starts transport ownership without waiting for network convergence.
  public func start() async {
    guard hasStarted == false else { return }
    hasStarted = true
    await recoverAssets(operation: "startup asset recovery")
    await repairRelationships(operation: "startup relationship repair")

    switch transport.storage {
    case .offline:
      observation.markTransportOffline()

    case .cloudKit(
      let containerIdentifier,
      let databaseScopes,
      let automaticallySync
    ):
      observation.markTransportStarting()
      let routes = storesByID.values.map(CloudDataStoreRoute.init(store:))
      let coordinator = CloudKitTransportCoordinator(
        configuration: .init(
          containerIdentifier: containerIdentifier,
          databaseScopes: databaseScopes,
          automaticallySync: automaticallySync
        ),
        descriptorsByRecordType: registry.descriptorsByRecordType,
        stateStore: CloudDataEngineStateStore(
          directoryURL: stores.engineStateDirectoryURL,
          containerIdentifier: containerIdentifier,
          wireSchemaFingerprint: schema.wireSchemaFingerprint,
          replayGeneration: schema.replayGeneration
        ),
        initialRoutes: routes,
        routeStore: { [weak self] remoteZone in
          guard let self else { return nil }
          return try await self.routeStore(for: remoteZone)
        },
        notifyRemoteZoneRemoval: { [stores] remoteZone, reason in
          await stores.notifyRemoteZoneRemoval(remoteZone, reason: reason)
        },
        observation: observation
      )
      self.coordinator = coordinator
      await coordinator.start()
    }
  }

  /// Explicitly asks every configured engine to fetch current changes.
  public func fetchChanges() async throws {
    guard transport.isOffline == false else {
      throw CloudDataTransportOperationError.offline
    }
    guard let coordinator else {
      throw CloudDataTransportOperationError.notStarted
    }
    try await coordinator.fetchChanges()
  }

  /// Reseeds durable work and explicitly asks each engine to send it.
  public func sendChanges() async throws {
    guard transport.isOffline == false else {
      throw CloudDataTransportOperationError.offline
    }
    guard let coordinator else {
      throw CloudDataTransportOperationError.notStarted
    }
    try await coordinator.sendChanges()
  }

  /// Restarts clean transport engines after the application resolves an
  /// account change for its retained local data.
  ///
  /// Calling this method authorizes the current local outbox to synchronize
  /// with the now-current iCloud account. If the product instead deletes or
  /// replaces account-scoped stores, construct a new stack after that work.
  public func resumeTransportAfterAccountChange() async throws {
    guard transport.isOffline == false else {
      throw CloudDataTransportOperationError.offline
    }
    guard let coordinator else {
      throw CloudDataTransportOperationError.notStarted
    }
    try await coordinator.resumeAfterAccountChange()
  }

  /// Recomputes local pending depth and reseeds engine pending sets.
  ///
  /// Call this on app/extension activation to recover writes authored by
  /// another process that could not signal this stack instance directly.
  public func rescanPendingChanges() async {
    await recoverAssets(operation: "asset rescan")
    await repairRelationships(operation: "relationship rescan")
    for store in storesByID.values {
      do {
        let metrics = try store.currentMetrics()
        observation.updateStoreMetrics(store.id, metrics: metrics)
      } catch {
        observation.record(
          .init(
            category: .localStore,
            operation: "rescan pending changes",
            message: String(error.localizedDescription.prefix(500)),
            databaseScope: store.configuration.remoteZone.databaseScope,
            zoneName: store.configuration.remoteZone.zoneID.zoneName
          )
        )
      }
    }
    await coordinator?.reseedPendingChanges(resetStaging: false)
  }

  private func repairRelationships(operation: String) async {
    for store in storesByID.values {
      do {
        try await store.syncDatabase.repairUnresolvedRelationships()
      } catch {
        observation.record(
          .init(
            category: .importFailure,
            operation: operation,
            message: String(error.localizedDescription.prefix(500)),
            databaseScope: store.configuration.remoteZone.databaseScope,
            zoneName: store.configuration.remoteZone.zoneID.zoneName
          )
        )
      }
    }
  }

  private func recoverAssets(operation: String) async {
    for store in storesByID.values {
      do {
        try await store.syncDatabase.recoverAssetTransfers()
        let metrics = try await store.syncDatabase.metrics()
        observation.updateStoreMetrics(store.id, metrics: metrics)
      } catch {
        if let metrics = try? await store.syncDatabase.metrics() {
          observation.updateStoreMetrics(store.id, metrics: metrics)
        }
        observation.record(
          .init(
            category: .importFailure,
            operation: operation,
            message: String(error.localizedDescription.prefix(500)),
            databaseScope: store.configuration.remoteZone.databaseScope,
            zoneName: store.configuration.remoteZone.zoneID.zoneName
          )
        )
      }
    }
  }

  private func openStore(
    _ configuration: CloudDataStoreConfiguration
  ) throws -> CloudDataStore {
    try Self.validate(store: configuration, transport: transport)
    if let existing = storesByID[configuration.id] {
      guard existing.configuration == configuration else {
        throw CloudDataStackSetupError.duplicateStoreID(configuration.id)
      }
      return existing
    }
    if let existing = storesByRemoteZone[configuration.remoteZone] {
      throw CloudDataStackSetupError.duplicateRemoteZone(
        existing.configuration.remoteZone
      )
    }
    if case .file(let url) = configuration.location {
      let normalizedURL = Self.normalizedStoreFileURL(url)
      if storesByFileURL[normalizedURL] != nil {
        throw CloudDataStackSetupError.duplicateStoreFileURL(normalizedURL)
      }
    }

    do {
      let modelConfiguration: ModelConfiguration
      switch configuration.location {
      case .inMemory:
        modelConfiguration = ModelConfiguration(
          schema: combinedSwiftDataSchema,
          isStoredInMemoryOnly: true,
          cloudKitDatabase: .none
        )

      case .file(let url):
        try FileManager.default.createDirectory(
          at: url.deletingLastPathComponent(),
          withIntermediateDirectories: true
        )
        modelConfiguration = ModelConfiguration(
          nil,
          schema: combinedSwiftDataSchema,
          url: url,
          cloudKitDatabase: .none
        )
      }

      let container = try ModelContainer(
        for: combinedSwiftDataSchema,
        configurations: [modelConfiguration]
      )
      let store = CloudDataStore(
        configuration: configuration,
        modelContainer: container,
        registry: registry,
        assetStore: assetStore,
        assetFileStore: CloudDataAssetFileStore(
          rootDirectoryURL: stores.engineStateDirectoryURL,
          storeID: configuration.id
        ),
        storeLock: CloudDataStoreLock()
      )
      store.setCommitHandler { [weak self] storeID, metrics in
        self?.handleLocalCommit(storeID: storeID, metrics: metrics)
      }
      storesByID[configuration.id] = store
      storesByRemoteZone[configuration.remoteZone] = store
      if case .file(let url) = configuration.location {
        storesByFileURL[Self.normalizedStoreFileURL(url)] = store
      }
      observation.markLocalStoreReady(
        configuration.id,
        scope: configuration.remoteZone.databaseScope,
        metrics: try store.currentMetrics()
      )
      return store
    } catch let error as CloudDataStackSetupError {
      observation.markLocalStoreFailed(
        configuration.id,
        scope: configuration.remoteZone.databaseScope,
        error: .init(
          category: .localStore,
          operation: "open local store",
          message: String(describing: error),
          databaseScope: configuration.remoteZone.databaseScope,
          zoneName: configuration.remoteZone.zoneID.zoneName
        )
      )
      throw error
    } catch {
      let setupError = CloudDataStackSetupError.localStoreOpenFailed(
        storeID: configuration.id,
        message: error.localizedDescription
      )
      observation.markLocalStoreFailed(
        configuration.id,
        scope: configuration.remoteZone.databaseScope,
        error: .init(
          category: .localStore,
          operation: "open local store",
          message: error.localizedDescription,
          databaseScope: configuration.remoteZone.databaseScope,
          zoneName: configuration.remoteZone.zoneID.zoneName
        )
      )
      throw setupError
    }
  }

  private func routeStore(
    for remoteZone: CloudDataRemoteZone
  ) async throws -> CloudDataStoreRoute? {
    if let existing = storesByRemoteZone[remoteZone] {
      return CloudDataStoreRoute(store: existing)
    }
    guard let configuration = try await stores.materializeStore(for: remoteZone) else {
      return nil
    }
    guard configuration.remoteZone == remoteZone else {
      throw CloudDataStackSetupError.remoteMaterializerReturnedMismatchedZone(
        expected: remoteZone,
        actual: configuration.remoteZone
      )
    }

    // The callback can suspend while another event materializes the same zone.
    if let existing = storesByRemoteZone[remoteZone] {
      return CloudDataStoreRoute(store: existing)
    }
    let store = try openStore(configuration)
    return CloudDataStoreRoute(store: store)
  }

  private func handleLocalCommit(
    storeID: CloudDataStoreID,
    metrics: CloudDataStoreMetrics
  ) {
    observation.updateStoreMetrics(storeID, metrics: metrics)
    guard
      let coordinator,
      let store = storesByID[storeID]
    else {
      return
    }
    let route = CloudDataStoreRoute(store: store)
    Task {
      await coordinator.localStoreDidCommit(route)
    }
  }

  private static func validate(
    stores: CloudDataStoreDirectory,
    transport: CloudDataTransportConfiguration
  ) throws {
    var storeIDs = Set<CloudDataStoreID>()
    var remoteZones = Set<CloudDataRemoteZone>()
    var storeFileURLs = Set<URL>()
    for store in stores.knownStores {
      try validate(store: store, transport: transport)
      guard storeIDs.insert(store.id).inserted else {
        throw CloudDataStackSetupError.duplicateStoreID(store.id)
      }
      guard remoteZones.insert(store.remoteZone).inserted else {
        throw CloudDataStackSetupError.duplicateRemoteZone(store.remoteZone)
      }
      if case .file(let url) = store.location {
        let normalizedURL = normalizedStoreFileURL(url)
        guard storeFileURLs.insert(normalizedURL).inserted else {
          throw CloudDataStackSetupError.duplicateStoreFileURL(normalizedURL)
        }
      }
    }

    if case .cloudKit(let identifier, let scopes, _) = transport.storage {
      guard identifier.isEmpty == false else {
        throw CloudDataStackSetupError.emptyContainerIdentifier
      }
      guard scopes.isEmpty == false else {
        throw CloudDataStackSetupError.noDatabaseScopes
      }
    }
  }

  private static func validate(
    store: CloudDataStoreConfiguration,
    transport: CloudDataTransportConfiguration
  ) throws {
    guard store.id.rawValue.isEmpty == false else {
      throw CloudDataStackSetupError.emptyStoreID
    }
    guard store.remoteZone.zoneID.zoneName.isEmpty == false else {
      throw CloudDataStackSetupError.emptyZoneName(storeID: store.id)
    }
    if case .named(let ownerName) = store.remoteZone.zoneID.owner,
      ownerName.isEmpty
    {
      throw CloudDataStackSetupError.emptyZoneOwner(storeID: store.id)
    }
    if store.remoteZone.databaseScope == .shared,
      store.remoteZone.zoneID.owner == .currentUser
    {
      throw CloudDataStackSetupError.sharedZoneRequiresNamedOwner(
        storeID: store.id
      )
    }
    if case .cloudKit(_, let scopes, _) = transport.storage,
      scopes.contains(store.remoteZone.databaseScope) == false
    {
      throw CloudDataStackSetupError.storeScopeNotEnabled(
        storeID: store.id,
        scope: store.remoteZone.databaseScope
      )
    }
  }

  private static func databaseScopes(
    stores: CloudDataStoreDirectory,
    transport: CloudDataTransportConfiguration
  ) -> Set<CloudDataDatabaseScope> {
    var scopes = Set(stores.knownStores.map { $0.remoteZone.databaseScope })
    if case .cloudKit(_, let configuredScopes, _) = transport.storage {
      scopes.formUnion(configuredScopes)
    }
    return scopes
  }

  private static func normalizedStoreFileURL(_ url: URL) -> URL {
    url.standardizedFileURL.resolvingSymlinksInPath()
  }
}

extension CloudDataTransportConfiguration {
  fileprivate var isOffline: Bool {
    if case .offline = storage { return true }
    return false
  }
}

struct CloudDataStoreRoute: Sendable {
  let storeID: CloudDataStoreID
  let remoteZone: CloudDataRemoteZone
  let database: CloudDataStoreDatabase

  @MainActor
  init(store: CloudDataStore) {
    self.storeID = store.id
    self.remoteZone = store.configuration.remoteZone
    self.database = store.syncDatabase
  }
}
