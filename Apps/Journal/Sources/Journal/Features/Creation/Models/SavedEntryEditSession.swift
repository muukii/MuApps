import Foundation
import JournalVault
import Observation
import TypedIdentifier

/// Detached values needed to begin editing one saved entry.
///
/// `SavedListView` resolves these values while its live SwiftData card is still
/// available, then hands them to `CreationView`. The edit flow never retains the
/// live model or infers its target from whichever tree row remains visible.
@MainActor
struct SavedEntryEditTarget {

  /// Vault that owns the persisted card being edited.
  let vaultID: VaultID

  /// Stable card identity passed to `VaultContentStore.updateCard` on Save.
  let cardID: JournalVault.Card.TypedID

  /// Detached text shown in the Editing context strip.
  let displaySummary: String

  /// Rehydrated, independently mutable draft for this edit session.
  let draft: CardEditDraft
}

/// Frozen saved-entry edit accepted by the input bar.
///
/// The edit session, destination, and draft snapshot are captured synchronously
/// before persistence can suspend. A later completion therefore cannot save to
/// another Vault or dismiss a newer edit session.
struct SavedEntryEditSubmission: Sendable {

  let sessionID: UUID
  let vaultID: VaultID
  let cardID: JournalVault.Card.TypedID
  let sourceDraftID: JournalVault.Card.TypedID
  let snapshot: CardEditDraftSnapshot
}

/// Owns one detached saved-entry edit independently from Root and Reply drafts.
///
/// Creation and Reply remain in `CreationComposerSession`; this session exists
/// only while the Editing context strip is visible. Dropping it restores the
/// previously visible creation destination without mutating either draft.
@MainActor
@Observable
final class SavedEntryEditSession: Identifiable {

  let id = UUID()
  let vaultID: VaultID
  let cardID: JournalVault.Card.TypedID
  let displaySummary: String
  let draft: CardEditDraft

  /// Whether the target still exists in the selected Vault's live tree.
  ///
  /// An unavailable target remains explicit in the Editing strip and cannot be
  /// saved. It never falls back to creating a new Card.
  private(set) var isTargetAvailable = true

  /// One-shot request that focuses an inline Text or Todo editor on entry.
  private(set) var focusRequestID: UUID?

  init(target: SavedEntryEditTarget) {
    vaultID = target.vaultID
    cardID = target.cardID
    displaySummary = target.displaySummary
    draft = target.draft
    focusRequestID = target.draft.composerMode == nil ? nil : UUID()
  }

  /// Applies the Home query's latest availability for the persisted target.
  func setTargetAvailability(_ isAvailable: Bool) {
    isTargetAvailable = isAvailable
  }

  /// Returns whether this edit can still save to the currently selected Vault.
  func isDestinationAvailable(in selectedVaultID: VaultID?) -> Bool {
    selectedVaultID == vaultID && isTargetAvailable
  }

  /// Consumes a pending inline-focus request exactly once.
  @discardableResult
  func consumeFocusRequest(_ requestID: UUID) -> Bool {
    guard focusRequestID == requestID else { return false }
    focusRequestID = nil
    return true
  }

  /// Switches Text and Todo without involving Creation or Reply state.
  func toggleComposerMode() {
    // Location is persisted metadata of the saved Card, not disposable input
    // owned by an empty composer placeholder.
    draft.toggleComposerMode(preservesLocation: true)
  }

  /// Freezes this session's target and content before persistence begins.
  func makeSubmission() -> SavedEntryEditSubmission? {
    guard draft.canSave, isTargetAvailable else { return nil }

    return SavedEntryEditSubmission(
      sessionID: id,
      vaultID: vaultID,
      cardID: cardID,
      sourceDraftID: draft.displayID,
      snapshot: draft.savingSnapshot()
    )
  }

  /// Checks that a completion still belongs to this exact edit session.
  func matches(_ submission: SavedEntryEditSubmission) -> Bool {
    submission.sessionID == id
      && submission.vaultID == vaultID
      && submission.cardID == cardID
      && submission.sourceDraftID == draft.displayID
  }

  /// Releases app-owned temporary copies when this edit is cancelled.
  func discard() {
    draft.savingSnapshot().removeTemporaryMediaFiles()
  }
}
