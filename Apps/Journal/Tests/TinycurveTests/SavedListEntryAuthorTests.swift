import JournalVault
import Testing

@testable import Tinycurve

@Suite("Saved list entry author presentation")
struct SavedListEntryAuthorTests {

  private let currentUserID = VaultActorID(rawValue: "current")
  private let contributorID = VaultActorID(rawValue: "contributor")

  @Test("A local pending Card is attributed to the current user")
  func localPendingUsesCurrentUser() {
    let directory = SavedListEntryAuthorDirectory(
      currentUserLookup: .available(currentUserID),
      cachedCurrentUserID: nil,
      shareCurrentUserID: currentUserID,
      displayNamesByActorID: [currentUserID: "  Hiroshi Kimura  "]
    )

    #expect(
      SavedListEntryAuthor(
        creatorIdentity: .localPending,
        directory: directory
      ) == .currentUser(displayName: "Hiroshi Kimura")
    )
  }

  @Test("A fresh container account overrides a stale cached share")
  func freshAccountOverridesCachedShare() {
    let nextUserID = VaultActorID(rawValue: "next-user")
    let directory = SavedListEntryAuthorDirectory(
      currentUserLookup: .available(nextUserID),
      cachedCurrentUserID: currentUserID,
      shareCurrentUserID: currentUserID,
      displayNamesByActorID: [currentUserID: "Old Account"]
    )

    #expect(directory.currentUserID == nextUserID)
    #expect(
      SavedListEntryAuthor(
        creatorIdentity: .synced(nextUserID),
        directory: directory
      ) == .currentUser(displayName: nil)
    )
  }

  @Test("Signed-out state never treats a retained share participant as current")
  func signedOutIgnoresRetainedShareCurrentUser() {
    let directory = SavedListEntryAuthorDirectory(
      currentUserLookup: .signedOut,
      cachedCurrentUserID: currentUserID,
      shareCurrentUserID: currentUserID,
      displayNamesByActorID: [currentUserID: "Old Account"]
    )

    #expect(directory.currentUserID == nil)
    #expect(
      SavedListEntryAuthor(
        creatorIdentity: .synced(currentUserID),
        directory: directory
      ) == .contributor(displayName: "Old Account")
    )
  }

  @Test("A transient lookup uses retained identity only when caches remain valid")
  func transientLookupUsesRetainedIdentity() {
    let directory = SavedListEntryAuthorDirectory(
      currentUserLookup: .temporarilyUnavailable,
      cachedCurrentUserID: currentUserID,
      shareCurrentUserID: currentUserID,
      displayNamesByActorID: [currentUserID: "Hiroshi Kimura"]
    )

    #expect(directory.currentUserID == currentUserID)
    #expect(
      SavedListEntryAuthor(
        creatorIdentity: .synced(currentUserID),
        directory: directory
      ) == .currentUser(displayName: "Hiroshi Kimura")
    )
  }

  @Test("Cleared account caches fail closed during a transient replacement lookup")
  func accountChangeInvalidationFailsClosed() {
    let directory = SavedListEntryAuthorDirectory(
      currentUserLookup: .temporarilyUnavailable,
      cachedCurrentUserID: nil,
      shareCurrentUserID: nil,
      displayNamesByActorID: [:]
    )

    #expect(directory.currentUserID == nil)
    #expect(
      SavedListEntryAuthor(
        creatorIdentity: .synced(currentUserID),
        directory: directory
      ) == .unknownContributor
    )
  }

  @Test("The current user falls back to localized You when no name is available")
  func currentUserWithoutNameUsesFallbackState() {
    let directory = SavedListEntryAuthorDirectory(
      currentUserLookup: .available(currentUserID),
      cachedCurrentUserID: nil,
      shareCurrentUserID: currentUserID,
      displayNamesByActorID: [:]
    )

    #expect(
      SavedListEntryAuthor(
        creatorIdentity: .synced(currentUserID),
        directory: directory
      ) == .currentUser(displayName: nil)
    )
  }

  @Test("A named participant resolves without exposing the opaque actor ID")
  func namedContributorResolves() {
    let directory = SavedListEntryAuthorDirectory(
      currentUserLookup: .available(currentUserID),
      cachedCurrentUserID: nil,
      shareCurrentUserID: currentUserID,
      displayNamesByActorID: [contributorID: "Ada Lovelace"]
    )

    #expect(
      SavedListEntryAuthor(
        creatorIdentity: .synced(contributorID),
        directory: directory
      ) == .contributor(displayName: "Ada Lovelace")
    )
  }

  @Test("Missing or invalid server creator information stays an explicit unknown")
  func unavailableCreatorUsesUnknownContributor() {
    let directory = SavedListEntryAuthorDirectory(
      currentUserLookup: .available(currentUserID),
      cachedCurrentUserID: nil,
      shareCurrentUserID: currentUserID,
      displayNamesByActorID: [contributorID: "   "]
    )

    #expect(
      SavedListEntryAuthor(
        creatorIdentity: .synced(contributorID),
        directory: directory
      ) == .unknownContributor
    )
    #expect(
      SavedListEntryAuthor(
        creatorIdentity: .synced(nil),
        directory: directory
      ) == .unknownContributor
    )
  }
}
