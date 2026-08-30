import CloudKitDataStack
import Foundation
import Synchronization

/// Opens and caches vault stores — exactly one `ModelContainer` per vault per
/// process — and fans local-mutation signals out to the sync layer.
///
/// One container per store file matters: SwiftUI observation and the sync
/// engine's background imports must flow through the same container for
/// changes to propagate between them. Every store open in the app (and in the
/// sync engine) goes through here.
public final class VaultStoreRegistry: Sendable {

  public let layout: VaultStoreLayout

  /// Recovery behavior inherited by every first store open in this process.
  public let openRecoveryPolicy: VaultContentStore.OpenRecoveryPolicy

  private struct State {
    var stores: [VaultID: VaultContentStore] = [:]
    var localMutationSubscribers: [UUID: AsyncStream<VaultID>.Continuation] = [:]
    var readySharedWithYouNoticeSubscribers: [UUID: AsyncStream<VaultID>.Continuation] = [:]
  }

  private let state = Mutex(State())
  @MainActor private var dataStack: CloudKitDataStack?

  public init(
    layout: VaultStoreLayout,
    openRecoveryPolicy: VaultContentStore.OpenRecoveryPolicy = .resetPreReleaseStore
  ) {
    self.layout = layout
    self.openRecoveryPolicy = openRecoveryPolicy
  }

  /// Creates a registry backed by the app process's single integrated stack.
  @MainActor
  init(
    layout: VaultStoreLayout,
    openRecoveryPolicy: VaultContentStore.OpenRecoveryPolicy = .resetPreReleaseStore,
    dataStack: CloudKitDataStack
  ) {
    self.layout = layout
    self.openRecoveryPolicy = openRecoveryPolicy
    self.dataStack = dataStack
  }

  /// Returns the vault's open store, opening it on first access. Opening
  /// happens inside the lock so concurrent callers can never race two
  /// containers onto the same store file.
  @MainActor
  public func store(for vaultID: VaultID) throws -> VaultContentStore {
    try state.withLock { state in
      if let store = state.stores[vaultID] {
        return store
      }
      let stack = try resolveDataStack()
      let storeID = VaultCloudDataStackSupport.storeID(for: vaultID)
      let cloudDataStore: CloudDataStore
      if let existing = stack.store(for: storeID) {
        cloudDataStore = existing
      } else {
        let configuration = VaultCloudDataStackSupport.ownedConfiguration(
          for: vaultID,
          layout: layout
        )
        do {
          cloudDataStore = try stack.openStore(configuration)
        } catch {
          guard openRecoveryPolicy == .resetPreReleaseStore else { throw error }
          try layout.resetPreReleaseContentStoreForCloudKitRecovery(for: vaultID)
          cloudDataStore = try stack.openStore(configuration)
        }
      }
      let store = VaultContentStore(
        vaultID: vaultID,
        cloudDataStore: cloudDataStore,
        layout: layout,
        onLocalMutation: { [weak self] in self?.broadcastLocalMutation(vaultID) }
      )
      state.stores[vaultID] = store
      return store
    }
  }

  /// Releases the cached store identity for a vault that is about to be
  /// deleted locally.
  ///
  /// The registry can't forcibly close a SwiftData `ModelContainer`; this
  /// method removes the registry's strong reference so the deletion flow can
  /// drop every app-owned handle before removing the vault directory.
  @MainActor
  public func discardStore(for vaultID: VaultID) async {
    state.withLock { state in
      _ = state.stores.removeValue(forKey: vaultID)
    }
    if let dataStack {
      _ = await dataStack.discardStore(
        for: VaultCloudDataStackSupport.storeID(for: vaultID)
      )
    }
  }

  /// Integrated package stack used by the app-owned transport/policy service.
  @MainActor
  var cloudDataStack: CloudKitDataStack {
    get throws { try resolveDataStack() }
  }

  /// A stream of vault IDs whose stores just saved local mutations. The sync
  /// engine consumes this to rescan package-owned durable CloudKit work without
  /// the stores knowing the engine exists.
  public func localMutations() -> AsyncStream<VaultID> {
    let id = UUID()
    return AsyncStream { continuation in
      state.withLock { $0.localMutationSubscribers[id] = continuation }
      continuation.onTermination = { [weak self] _ in
        self?.state.withLock { _ = $0.localMutationSubscribers.removeValue(forKey: id) }
      }
    }
  }

  /// A stream of vault IDs whose local-only Shared with You notice crossed from
  /// waiting to ready after a locally staged Activity reached CloudKit.
  ///
  /// The app process consumes this event to drain the local delivery row. It
  /// is deliberately separate from ``localMutations()``: sending a normal
  /// outbox mutation does not mean the system may post a Messages notice yet.
  public func readySharedWithYouNotices() -> AsyncStream<VaultID> {
    let id = UUID()
    return AsyncStream { continuation in
      state.withLock { $0.readySharedWithYouNoticeSubscribers[id] = continuation }
      continuation.onTermination = { [weak self] _ in
        self?.state.withLock {
          _ = $0.readySharedWithYouNoticeSubscribers.removeValue(forKey: id)
        }
      }
    }
  }

  /// Broadcasts the acknowledgement transition for one vault.
  ///
  /// The integrated sync engine calls this only after a package acknowledgement
  /// durably changes a matching local notice from waiting to ready. Import,
  /// duplicate acknowledgement, and non-Activity save paths must not call it.
  public func notifySharedWithYouNoticeReady(for vaultID: VaultID) {
    let continuations = state.withLock {
      Array($0.readySharedWithYouNoticeSubscribers.values)
    }
    for continuation in continuations {
      continuation.yield(vaultID)
    }
  }

  private func broadcastLocalMutation(_ vaultID: VaultID) {
    let continuations = state.withLock { Array($0.localMutationSubscribers.values) }
    for continuation in continuations {
      continuation.yield(vaultID)
    }
  }

  @MainActor
  private func resolveDataStack() throws -> CloudKitDataStack {
    if let dataStack { return dataStack }

    let resolver = VaultCloudDataStoreResolver(layout: layout)
    let stack = try CloudKitDataStack(
      schema: VaultDataSchema.makeCloudDataSchema(),
      stores: CloudDataStoreDirectory(
        knownStores: [],
        engineStateDirectoryURL: layout.syncStateDirectoryURL,
        coordinationForStore: { [layout] storeID in
          VaultCloudDataStackSupport.coordination(for: storeID, layout: layout)
        }
      ),
      transport: .offline,
      assetStore: VaultCloudDataStackSupport.assetStore(resolver: resolver),
      storePolicy: VaultCloudDataStackSupport.storePolicy(layout: layout)
    )
    resolver.connect(to: stack)
    dataStack = stack
    return stack
  }
}
