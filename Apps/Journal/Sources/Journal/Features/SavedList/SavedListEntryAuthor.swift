import CloudKit
import Foundation
import JournalVault

/// Whether a Card is still local-only or has server-confirmed creator fields.
nonisolated enum SavedListCardCreatorIdentity: Equatable, Sendable {
  /// CloudKit has not acknowledged this locally authored Card yet.
  case localPending

  /// CloudKit acknowledged the Card. The associated identity stays `nil` when
  /// its archived system fields are unavailable or fail validation.
  case synced(VaultActorID?)
}

/// Participant names currently available for one Vault's author presentation.
///
/// The directory is an ephemeral projection of a live `CKShare`. Names remain
/// optional because CloudKit exposes `nameComponents` only when available.
nonisolated struct SavedListEntryAuthorDirectory: Equatable, Sendable {

  let currentUserID: VaultActorID?
  let displayNamesByActorID: [VaultActorID: String]

  init(
    currentUserLookup: VaultCurrentUserActorIDLookup,
    cachedCurrentUserID: VaultActorID?,
    shareCurrentUserID: VaultActorID?,
    displayNamesByActorID: [VaultActorID: String]
  ) {
    switch currentUserLookup {
    case .available(let currentUserID):
      // A fresh container lookup is authoritative when an older retained share
      // still describes the account used moments earlier.
      self.currentUserID = currentUserID

    case .signedOut:
      self.currentUserID = nil

    case .temporarilyUnavailable:
      self.currentUserID = shareCurrentUserID ?? cachedCurrentUserID
    }
    self.displayNamesByActorID = displayNamesByActorID.compactMapValues(Self.normalizedName)
  }

  /// Projects the current CloudKit share roster into immutable display values.
  @MainActor
  init(
    currentUserLookup: VaultCurrentUserActorIDLookup,
    cachedCurrentUserID: VaultActorID?,
    share: CKShare?
  ) {
    var displayNamesByActorID: [VaultActorID: String] = [:]

    func include(_ participant: CKShare.Participant) {
      guard
        let userRecordID = participant.userIdentity.userRecordID,
        let nameComponents = participant.userIdentity.nameComponents
      else {
        return
      }

      let actorID = VaultActorID(rawValue: userRecordID.recordName)
      let displayName = PersonNameComponentsFormatter.localizedString(
        from: nameComponents,
        style: .default,
        options: []
      )
      if let normalizedName = Self.normalizedName(displayName) {
        displayNamesByActorID[actorID] = normalizedName
      }
    }

    share?.participants.forEach(include)
    if let currentUserParticipant = share?.currentUserParticipant {
      include(currentUserParticipant)
    }

    let shareCurrentUserID = share?.currentUserParticipant?.userIdentity.userRecordID.map {
      VaultActorID(rawValue: $0.recordName)
    }
    self.init(
      currentUserLookup: currentUserLookup,
      cachedCurrentUserID: cachedCurrentUserID,
      shareCurrentUserID: shareCurrentUserID,
      displayNamesByActorID: displayNamesByActorID
    )
  }

  func displayName(for actorID: VaultActorID?) -> String? {
    actorID.flatMap { displayNamesByActorID[$0] }
  }

  private static func normalizedName(_ value: String) -> String? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}

/// Author state rendered in a saved Card's swipe disclosure.
///
/// It keeps localization out of the projection layer: the View maps the two
/// fallback cases to localized copy while resolved participant names remain
/// verbatim user data.
nonisolated enum SavedListEntryAuthor: Equatable, Sendable {
  /// The Card belongs to the current iCloud user.
  case currentUser(displayName: String?)

  /// The Card belongs to another participant whose name is available.
  case contributor(displayName: String)

  /// The server creator is known to be non-local or unreadable, but no safe
  /// participant-facing name is available.
  case unknownContributor

  init(
    creatorIdentity: SavedListCardCreatorIdentity,
    directory: SavedListEntryAuthorDirectory
  ) {
    switch creatorIdentity {
    case .localPending:
      self = .currentUser(
        displayName: directory.displayName(for: directory.currentUserID)
      )

    case .synced(let actorID):
      guard let actorID else {
        self = .unknownContributor
        return
      }

      if actorID == directory.currentUserID {
        self = .currentUser(displayName: directory.displayName(for: actorID))
      } else if let displayName = directory.displayName(for: actorID) {
        self = .contributor(displayName: displayName)
      } else {
        self = .unknownContributor
      }
    }
  }
}
