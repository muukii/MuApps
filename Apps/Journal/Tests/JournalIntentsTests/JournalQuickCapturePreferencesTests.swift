import Foundation
import Testing

@testable import JournalIntents
import JournalVault

struct JournalQuickCapturePreferencesTests {
  @Test
  func shareDestination_isEnvironmentScopedAndResolvesWritableDescriptor() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let preferences = JournalQuickCapturePreferences { environment in
      let directory = root.appending(path: environment.rawValue)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      return VaultStoreLayout(rootDirectoryURL: directory)
    }
    let developmentVault = JournalWritableVault(id: VaultID(), title: "Development")
    let productionVault = JournalWritableVault(id: VaultID(), title: "Production")

    try preferences.setSelectedVault(developmentVault, environment: .development)
    try preferences.setSelectedVault(productionVault, environment: .production)

    #expect(try preferences.selectedVaultID(environment: .development) == developmentVault.id)
    #expect(try preferences.selectedVaultID(environment: .production) == productionVault.id)
    #expect(
      try preferences.selectedVault(
        from: [developmentVault, productionVault],
        environment: .development
      ) == developmentVault
    )
  }

  @Test
  func shareDestination_doesNotFallbackWhenStoredVaultIsNoLongerWritable() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let preferences = JournalQuickCapturePreferences { environment in
      let directory = root.appending(path: environment.rawValue)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      return VaultStoreLayout(rootDirectoryURL: directory)
    }
    #expect(try preferences.selectedVaultID(environment: .development) == nil)
    let removedVault = JournalWritableVault(id: VaultID(), title: "Removed")
    let otherVault = JournalWritableVault(id: VaultID(), title: "Other")
    try preferences.setSelectedVault(removedVault, environment: .development)

    let resolved = try preferences.selectedVault(
      from: [otherVault],
      environment: .development
    )

    #expect(resolved == nil)
    try preferences.setSelectedVault(nil, environment: .development)
    #expect(try preferences.selectedVaultID(environment: .development) == nil)
  }
}
