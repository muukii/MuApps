import Testing

@testable import Tinycurve

@Suite("Journal feature flags")
@MainActor
struct JournalFeatureFlagsTests {

  @Test("Profile editing follows the named condition and iOS platform boundary")
  func profileMatchesBuildConfiguration() {
    #if TINYCURVE_PROFILE && os(iOS)
      #expect(JournalFeatureFlags.isProfileEnabled)
    #else
      #expect(!JournalFeatureFlags.isProfileEnabled)
    #endif
  }

  @Test("Saved Entry export follows the named compilation condition")
  func savedEntryExportMatchesBuildConfiguration() {
    #if TINYCURVE_SAVED_ENTRY_EXPORT
      #expect(JournalFeatureFlags.isSavedEntryExportEnabled)
    #else
      #expect(!JournalFeatureFlags.isSavedEntryExportEnabled)
    #endif
  }
}
