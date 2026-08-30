import CloudKitDataStack
import Foundation
import OSLog

/// Process composition returned to the Tinycurve application target.
///
/// The app receives domain-level registry, sync commands, and observation. The
/// integrated package stack stays retained behind those values instead of
/// becoming a second setup surface in application code.
@MainActor
public struct VaultCloudDataRuntime {
  public let registry: VaultStoreRegistry
  public let syncEngine: any VaultSyncEngine
  public let syncObservation: VaultSyncObservation
}

/// Builds SwiftData and CloudKit as one Vault persistence subsystem.
public enum VaultCloudDataRuntimeFactory {

  /// Creates the production App Group runtime with one package-owned transport.
  @MainActor
  public static func cloudKit(
    layout: VaultStoreLayout,
    catalog: VaultCatalogStore
  ) throws -> VaultCloudDataRuntime {
    let resolver = VaultCloudDataStoreResolver(layout: layout)
    let directoryHooks = VaultCloudDataDirectoryHooks(layout: layout, catalog: catalog)
    let eventRouter = VaultCloudDataEventRouter()
    let stack = try makeStack(
      layout: layout,
      catalog: catalog,
      resolver: resolver,
      directoryHooks: directoryHooks,
      transport: .cloudKit(
        containerIdentifier: VaultCloudKitContainer.identifier,
        databaseScopes: [.private, .shared],
        subscriptionIDs: VaultSyncEngineSubscription.cloudDataIDs
      ),
      eventHandler: CloudDataTransportEventHandler { event in
        await eventRouter.handle(event)
      }
    )
    resolver.connect(to: stack)

    let registry = VaultStoreRegistry(layout: layout, dataStack: stack)
    directoryHooks.connect(registry: registry)
    let syncEngine = CloudKitDataVaultSyncEngine(
      stack: stack,
      layout: layout,
      catalog: catalog,
      registry: registry
    )
    eventRouter.connect(engine: syncEngine)

    return VaultCloudDataRuntime(
      registry: registry,
      syncEngine: syncEngine,
      syncObservation: VaultSyncObservation(cloudDataObservation: stack.observation)
    )
  }

  /// Creates the same integrated local stack with remote transport disabled.
  @MainActor
  public static func offline(
    layout: VaultStoreLayout,
    catalog: VaultCatalogStore
  ) throws -> VaultCloudDataRuntime {
    let resolver = VaultCloudDataStoreResolver(layout: layout)
    let directoryHooks = VaultCloudDataDirectoryHooks(layout: layout, catalog: catalog)
    let stack = try makeStack(
      layout: layout,
      catalog: catalog,
      resolver: resolver,
      directoryHooks: directoryHooks,
      transport: .offline,
      eventHandler: .none
    )
    resolver.connect(to: stack)

    let registry = VaultStoreRegistry(layout: layout, dataStack: stack)
    directoryHooks.connect(registry: registry)
    return VaultCloudDataRuntime(
      registry: registry,
      syncEngine: LoggingVaultSyncEngine(registry: registry),
      syncObservation: VaultSyncObservation(cloudDataObservation: stack.observation)
    )
  }

  @MainActor
  private static func makeStack(
    layout: VaultStoreLayout,
    catalog: VaultCatalogStore,
    resolver: VaultCloudDataStoreResolver,
    directoryHooks: VaultCloudDataDirectoryHooks,
    transport: CloudDataTransportConfiguration,
    eventHandler: CloudDataTransportEventHandler
  ) throws -> CloudKitDataStack {
    let knownStores = try catalog.vaultDescriptors().map {
      VaultCloudDataStackSupport.configuration(for: $0, layout: layout)
    }
    return try CloudKitDataStack(
      schema: VaultDataSchema.makeCloudDataSchema(),
      stores: CloudDataStoreDirectory(
        knownStores: knownStores,
        engineStateDirectoryURL: layout.syncStateDirectoryURL,
        materializeStoreForRemoteZone: { remoteZone in
          try await directoryHooks.materializeStore(for: remoteZone)
        },
        handleRemoteZoneRemoval: { remoteZone, reason in
          await directoryHooks.handleRemoval(of: remoteZone, reason: reason)
        },
        recoverLocalStoreOpenFailure: { configuration, error in
          try VaultCloudDataStackSupport.recoverLocalStoreOpenFailure(
            configuration,
            error: error,
            layout: layout
          )
        },
        coordinationForStore: { storeID in
          VaultCloudDataStackSupport.coordination(for: storeID, layout: layout)
        }
      ),
      transport: transport,
      assetStore: VaultCloudDataStackSupport.assetStore(resolver: resolver),
      storePolicy: VaultCloudDataStackSupport.storePolicy(layout: layout),
      eventHandler: eventHandler
    )
  }
}

/// Late-bound event sink that avoids a stack -> handler -> engine -> stack
/// retain cycle.
@MainActor
private final class VaultCloudDataEventRouter: Sendable {
  private weak var engine: CloudKitDataVaultSyncEngine?

  func connect(engine: CloudKitDataVaultSyncEngine) {
    self.engine = engine
  }

  func handle(_ event: CloudDataTransportEvent) async {
    await engine?.handle(event)
  }
}

/// Catalog and filesystem behavior invoked when CKSyncEngine discovers or
/// removes an otherwise unknown custom zone.
@MainActor
private final class VaultCloudDataDirectoryHooks: Sendable {
  private let layout: VaultStoreLayout
  private let catalog: VaultCatalogStore
  private let log = Logger(subsystem: "app.muukii.journal", category: "VaultSync")
  private weak var registry: VaultStoreRegistry?

  init(layout: VaultStoreLayout, catalog: VaultCatalogStore) {
    self.layout = layout
    self.catalog = catalog
  }

  func connect(registry: VaultStoreRegistry) {
    self.registry = registry
  }

  func materializeStore(
    for remoteZone: CloudDataRemoteZone
  ) throws -> CloudDataStoreConfiguration? {
    guard let descriptor = VaultCloudDataStackSupport.descriptor(for: remoteZone) else {
      return nil
    }
    try catalog.materializeRemoteVault(descriptor)
    return VaultCloudDataStackSupport.configuration(for: descriptor, layout: layout)
  }

  func handleRemoval(
    of remoteZone: CloudDataRemoteZone,
    reason: CloudDataRemoteZoneRemovalReason
  ) async {
    guard let vaultID = VaultID(zoneName: remoteZone.zoneID.zoneName) else { return }

    do {
      guard
        let current = try catalog.vaultDescriptors().first(where: {
          $0.vaultID == vaultID
        }), VaultCloudDataStackSupport.remoteZone(for: current) == remoteZone
      else {
        return
      }

      await registry?.discardStore(for: vaultID)
      try layout.removeVaultDirectory(for: vaultID)
      try catalog.deleteVault(vaultID: vaultID)
      log.info(
        "Vault zone removed remotely (\(reason.rawValue, privacy: .public)): \(vaultID.uuidString, privacy: .public)"
      )
    } catch {
      log.error(
        "remove remotely deleted Vault \(vaultID.uuidString, privacy: .public) failed: \(error)"
      )
    }
  }
}
