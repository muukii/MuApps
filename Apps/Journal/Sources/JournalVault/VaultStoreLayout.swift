import Foundation

/// On-disk layout of Journal's vault persistence tree.
///
/// ```text
/// <App Group>/Journal/
///   development/               Debug and iOS Simulator, CloudKit Development
///   production/                DebugProduction on device/Mac,
///                              Release/TestFlight/App Store,
///                              CloudKit Production database
///     Containers/<container-id>/Data/
///       catalog.sqlite           VaultCatalogStore
///       Vaults/
///         <vault-id>/
///           store.sqlite         VaultContentStore(vaultID)
///           media/               attachment bytes, one file per attachment id
///           .authored-write.lock  advisory lock for app/extension authored writes
///       SyncState/               CKSyncEngine state envelopes. Engine state
///                                is per CloudKit *database* (private / shared),
///                                not per vault, so it lives at the container root.
/// ```
///
/// Per-vault sync bookkeeping (record system fields, the pending-mutation
/// outbox) deliberately lives *inside* each vault's `store.sqlite`
/// (package-owned sync metadata and outbox rows), so deleting, resetting, or repairing
/// one vault is a vault-directory-scoped operation that cannot touch its
/// siblings.
///
/// This type is only path math plus directory creation; it holds no open
/// stores. Tests point `rootDirectoryURL` at a temporary directory.
public struct VaultStoreLayout: Hashable, Sendable {

  /// App Group backing the shared tree, so app extensions (the widget) can read
  /// the same files. Must be listed in the entitlements of every process that
  /// opens vault stores.
  public static let appGroupIdentifier = "group.app.muukii.journal"

  public let rootDirectoryURL: URL

  public init(rootDirectoryURL: URL) {
    self.rootDirectoryURL = rootDirectoryURL
  }

  /// The app/widget layout for one CloudKit environment.
  ///
  /// Development and production CloudKit databases are independent, so their
  /// local catalog, vault stores, media, and CKSyncEngine tokens must not share
  /// one on-disk root.
  public static func appGroup(
    cloudKitEnvironment: VaultCloudKitEnvironment = .current
  ) throws -> VaultStoreLayout {
    try publishedLayout(in: containersDirectory(cloudKitEnvironment: cloudKitEnvironment))
  }

  public static func containersDirectory(
    cloudKitEnvironment: VaultCloudKitEnvironment = .current
  ) throws -> URL {
    guard let container = FileManager.default.containerURL(
      forSecurityApplicationGroupIdentifier: appGroupIdentifier
    ) else {
      throw Error.appGroupContainerUnavailable
    }
    return appGroupRootDirectoryURL(
      containerURL: container,
      cloudKitEnvironment: cloudKitEnvironment
    ).appending(path: "Containers", directoryHint: .isDirectory)
  }

  /// Only the app creates containers. Extensions resolve the published UUID
  /// relative to their own App Group URL, which can change across installs.
  public static func publishDefault(directory: URL) throws {
    let root = directory.deletingLastPathComponent().deletingLastPathComponent()
    guard let id = UUID(uuidString: directory.deletingLastPathComponent().lastPathComponent),
      directory.lastPathComponent == "Data"
    else { throw CocoaError(.fileReadCorruptFile) }
    try JSONEncoder().encode(id).write(to: root.appending(path: ".default"), options: .atomic)
  }

  static func publishedLayout(in root: URL) throws -> VaultStoreLayout {
    let data = try Data(contentsOf: root.appending(path: ".default"))
    let id = try JSONDecoder().decode(UUID.self, from: data)
    let container = root.appending(path: id.uuidString)
    let directory = container.appending(path: "Data", directoryHint: .isDirectory)
    // Retirement marks the record before the next launch deletes its files.
    struct Record: Decodable {
      let state: String
    }
    let metadata = try Data(contentsOf: container.appending(path: "container.json"))
    guard try JSONDecoder().decode(Record.self, from: metadata).state == "active",
      try directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
    else { throw CocoaError(.fileReadCorruptFile) }
    return VaultStoreLayout(rootDirectoryURL: directory)
  }

  static func appGroupRootDirectoryURL(
    containerURL: URL,
    cloudKitEnvironment: VaultCloudKitEnvironment
  ) -> URL {
    containerURL
      .appending(path: "Journal", directoryHint: .isDirectory)
      .appending(path: cloudKitEnvironment.storageDirectoryName, directoryHint: .isDirectory)
  }

  // MARK: - Paths

  public var catalogStoreURL: URL {
    rootDirectoryURL.appending(path: "catalog.sqlite", directoryHint: .notDirectory)
  }

  public var vaultsDirectoryURL: URL {
    rootDirectoryURL.appending(path: "Vaults", directoryHint: .isDirectory)
  }

  public var syncStateDirectoryURL: URL {
    rootDirectoryURL.appending(path: "SyncState", directoryHint: .isDirectory)
  }

  public func vaultDirectoryURL(for vaultID: VaultID) -> URL {
    vaultsDirectoryURL.appending(path: vaultID.uuidString, directoryHint: .isDirectory)
  }

  public func contentStoreURL(for vaultID: VaultID) -> URL {
    vaultDirectoryURL(for: vaultID).appending(path: "store.sqlite", directoryHint: .notDirectory)
  }

  public func mediaDirectoryURL(for vaultID: VaultID) -> URL {
    vaultDirectoryURL(for: vaultID).appending(path: "media", directoryHint: .isDirectory)
  }

  /// Stable per-vault advisory-lock file shared by every App Group process.
  ///
  /// It contains no user data. `VaultAuthoredWriteCoordinator` uses it to
  /// serialize authored writes with sync import/acknowledgement, retention, and
  /// Shared with You local delivery; the Pulse singleton is one such critical
  /// fetch-then-insert transaction.
  func authoredWriteLockFileURL(for vaultID: VaultID) -> URL {
    vaultDirectoryURL(for: vaultID)
      .appending(path: ".authored-write.lock", directoryHint: .notDirectory)
  }

  public func syncStateFileURLs() -> [URL] {
    [
      syncStateDirectoryURL.appending(
        path: "cksyncengine-private.json", directoryHint: .notDirectory),
      syncStateDirectoryURL.appending(
        path: "cksyncengine-shared.json", directoryHint: .notDirectory),
    ]
  }

  // MARK: - Directory creation

  /// Creates the root, `Vaults/`, and `SyncState/` directories. Idempotent.
  public func ensureRootDirectories() throws {
    try FileManager.default.createDirectory(
      at: vaultsDirectoryURL,
      withIntermediateDirectories: true
    )
    try FileManager.default.createDirectory(
      at: syncStateDirectoryURL,
      withIntermediateDirectories: true
    )
  }

  /// Creates one vault's directory and its `media/` subdirectory. Idempotent.
  public func ensureVaultDirectories(for vaultID: VaultID) throws {
    try FileManager.default.createDirectory(
      at: mediaDirectoryURL(for: vaultID),
      withIntermediateDirectories: true
    )
  }

  /// Removes one vault's entire on-disk content directory.
  ///
  /// This is the local half of vault deletion. Callers must first release any
  /// cached store/instance references they own; SwiftData doesn't expose an
  /// explicit close operation for `ModelContainer`.
  public func removeVaultDirectory(for vaultID: VaultID) throws {
    let directoryURL = vaultDirectoryURL(for: vaultID)
    if FileManager.default.fileExists(atPath: directoryURL.path) {
      try FileManager.default.removeItem(at: directoryURL)
    }
  }

  /// Removes one vault's local content database and media files.
  ///
  /// Content deletion is intentionally scoped to `Vaults/<vault-id>/`: the
  /// catalog and sibling vault stores are left untouched. Database-wide engine
  /// state is invalidated so the replacement store receives a full refetch.
  /// Pre-release schema breaks use this instead of carrying migration code for
  /// shapes that never shipped.
  func resetPreReleaseContentStoreForCloudKitRecovery(for vaultID: VaultID) throws {
    let storeURL = contentStoreURL(for: vaultID)
    let fileManager = FileManager.default
    let storeSidecarNames = [
      storeURL.lastPathComponent,
      "\(storeURL.lastPathComponent)-shm",
      "\(storeURL.lastPathComponent)-wal",
    ]

    for fileName in storeSidecarNames {
      let fileURL = storeURL.deletingLastPathComponent()
        .appending(path: fileName, directoryHint: .notDirectory)
      if fileManager.fileExists(atPath: fileURL.path) {
        try fileManager.removeItem(at: fileURL)
      }
    }

    let mediaURL = mediaDirectoryURL(for: vaultID)
    if fileManager.fileExists(atPath: mediaURL.path) {
      try fileManager.removeItem(at: mediaURL)
    }
    try ensureVaultDirectories(for: vaultID)
    try resetCloudKitSyncStateFiles()
  }

  func resetCloudKitSyncStateFiles() throws {
    let fileManager = FileManager.default
    let legacyFileURLs = [
      syncStateDirectoryURL.appending(path: "private-database.json", directoryHint: .notDirectory),
      syncStateDirectoryURL.appending(path: "shared-database.json", directoryHint: .notDirectory),
    ]
    for fileURL in syncStateFileURLs() + legacyFileURLs
    where fileManager.fileExists(atPath: fileURL.path) {
      try fileManager.removeItem(at: fileURL)
    }
  }
}

// MARK: - Errors

extension VaultStoreLayout {

  public enum Error: Swift.Error {
    /// The App Group container couldn't be resolved — the entitlement is missing
    /// or misconfigured.
    case appGroupContainerUnavailable
  }
}
