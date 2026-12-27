import Foundation
import JournalVault

/// App Group preferences for the most recent successful Share destination.
///
/// Each published container owns its destination. Resolve its current title
/// and permission from the catalog before posting.
public struct JournalQuickCapturePreferences: Sendable {
  private let layout: @Sendable (VaultCloudKitEnvironment) throws -> VaultStoreLayout

  public init() {
    self.init { try VaultStoreLayout.appGroup(cloudKitEnvironment: $0) }
  }

  init(layout: @escaping @Sendable (VaultCloudKitEnvironment) throws -> VaultStoreLayout) {
    self.layout = layout
  }

  private func destinationURL(for environment: VaultCloudKitEnvironment) throws -> URL {
    try layout(environment).rootDirectoryURL.appending(path: "quick-capture-vault")
  }

  /// Returns the remembered destination, or `nil` before a Share post succeeds.
  ///
  /// A malformed stored identifier is reported instead of being replaced with
  /// another vault. System entry points must never silently post elsewhere.
  public func selectedVaultID(
    environment: VaultCloudKitEnvironment = .current
  ) throws -> VaultID? {
    let url = try destinationURL(for: environment)
    let value: String
    do {
      value = try String(contentsOf: url, encoding: .utf8)
    } catch CocoaError.fileReadNoSuchFile {
      return nil
    }
    guard let vaultID = VaultID(uuidString: value) else {
      throw Error.invalidStoredVaultIdentifier(value)
    }
    return vaultID
  }

  /// Persists a writable-vault descriptor as the successful Share destination.
  public func setSelectedVault(
    _ vault: JournalWritableVault?,
    environment: VaultCloudKitEnvironment = .current
  ) throws {
    try setSelectedVaultID(vault?.id, environment: environment)
  }

  /// Persists a typed vault identifier as the successful Share destination.
  ///
  /// Callers accepting arbitrary ids should validate them with
  /// `JournalPostingService.writableVaults()` before storing the selection.
  public func setSelectedVaultID(
    _ vaultID: VaultID?,
    environment: VaultCloudKitEnvironment = .current
  ) throws {
    let url = try destinationURL(for: environment)
    if let vaultID {
      try vaultID.uuidString.write(to: url, atomically: true, encoding: .utf8)
    } else {
      do {
        try FileManager.default.removeItem(at: url)
      } catch CocoaError.fileNoSuchFile {
        return
      }
    }
  }

  /// Resolves the stored id against an already-validated writable vault list.
  ///
  /// Returning `nil` for a stale or now-read-only selection leaves the Share
  /// destination unselected without choosing a replacement.
  public func selectedVault(
    from writableVaults: [JournalWritableVault],
    environment: VaultCloudKitEnvironment = .current
  ) throws -> JournalWritableVault? {
    guard let selectedVaultID = try selectedVaultID(environment: environment) else {
      return nil
    }
    return writableVaults.first { $0.id == selectedVaultID }
  }
}

extension JournalQuickCapturePreferences {
  public enum Error: Swift.Error, LocalizedError, Sendable {
    case invalidStoredVaultIdentifier(String)

    public var errorDescription: String? {
      "The remembered Share destination is invalid. Choose a Vault in the Share sheet."
    }
  }
}
