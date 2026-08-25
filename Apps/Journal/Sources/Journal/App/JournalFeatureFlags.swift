/// Compile-time gates for user-facing Journal capabilities.
///
/// Keep these flags close to the app target: they control user-facing entry
/// points, while lower-level models and renderers may still need to decode data
/// that was created while a feature was enabled.
enum JournalFeatureFlags {

  /// Shows the in-development public profile-image editing flow.
  ///
  /// The named condition is intentionally enabled only by the normal Debug
  /// configuration, and the platform check keeps native macOS from constructing
  /// a profile client or exposing an edit destination. DebugProduction and
  /// Release stay off so unfinished UI cannot read or mutate the public Users
  /// record in CloudKit Production.
  static var isProfileImageEnabled: Bool {
    #if TINYCURVE_PROFILE_IMAGE && os(iOS)
      true
    #else
      false
    #endif
  }

  /// Shows user-facing Vault collaboration entry points and notifications.
  ///
  /// Keep the lower-level CloudKit share acceptance and sync paths available so
  /// an existing participant Vault remains usable while collaboration UI is
  /// temporarily hidden from current builds.
  static var isVaultCollaborationEnabled: Bool {
    #if TINYCURVE_VAULT_COLLABORATION
      true
    #else
      false
    #endif
  }

  /// Shows Apple Journaling Suggestions capture entry points.
  ///
  /// Suggestion capture is available in iPhone and iPad builds so in-app menus
  /// and system Quick Capture expose the same set of actions. Native macOS never
  /// exposes it because the framework is only available to iOS-family builds.
  static var isJournalingSuggestionsCaptureEnabled: Bool {
    #if os(iOS)
      true
    #else
      false
    #endif
  }
}
