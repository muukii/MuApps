import CapturePhoto
import CoreGraphics
import Foundation
import JournalVault
import Testing
import TypedIdentifier

@testable import Tinycurve

/// Characterizes the detached ownership and stale-completion boundary for one
/// saved-entry edit shown through the shared composer.
@Suite("Saved entry composer edit session")
@MainActor
struct SavedEntryEditSessionTests {

  @Test("Edit input stays isolated from unpublished Root and Reply drafts")
  func preservesCreationDrafts() {
    let creation = CreationComposerSession()
    creation.activeDraft.text = "Unpublished root"

    let replyTarget = SavedListReplyTarget(
      vaultID: VaultID(),
      parentEdgeID: CardEdge.TypedID(UUID()),
      cardID: Card.TypedID(UUID()),
      ownerRootEdgeID: CardEdge.TypedID(UUID()),
      displaySummary: "Parent"
    )
    creation.selectReplyTarget(replyTarget)
    creation.activeDraft.text = "Unpublished reply"

    let editDraft = CardEditDraft(
      displayID: Card.TypedID(UUID()),
      kind: .text,
      text: "Saved entry"
    )
    let edit = session(draft: editDraft)
    edit.draft.text = "Edited entry"

    #expect(creation.activeDraft.text == "Unpublished reply")
    creation.cancelReply(requestFocus: false)
    #expect(creation.activeDraft.text == "Unpublished root")
  }

  @Test("Submission freezes the saved target and content")
  func freezesSubmission() throws {
    let vaultID = VaultID()
    let cardID = Card.TypedID(UUID())
    let draft = CardEditDraft(
      displayID: cardID,
      kind: .text,
      text: "Before save"
    )
    let edit = SavedEntryEditSession(
      target: SavedEntryEditTarget(
        vaultID: vaultID,
        cardID: cardID,
        displaySummary: "Before save",
        draft: draft
      )
    )

    let submission = try #require(edit.makeSubmission())
    draft.text = "After save tap"

    #expect(submission.vaultID == vaultID)
    #expect(submission.cardID == cardID)
    #expect(submission.sourceDraftID == cardID)
    #expect(submission.snapshot.text == "Before save")
    #expect(edit.matches(submission))
  }

  @Test("An unavailable saved target cannot produce a submission")
  func rejectsUnavailableTarget() {
    let edit = session(draft: CardEditDraft(text: "Still editable"))

    edit.setTargetAvailability(false)

    #expect(edit.makeSubmission() == nil)
    #expect(edit.isDestinationAvailable(in: edit.vaultID) == false)
  }

  @Test("A submission from another edit session is stale")
  func rejectsAnotherSessionCompletion() throws {
    let cardID = Card.TypedID(UUID())
    let first = session(
      draft: CardEditDraft(displayID: cardID, kind: .text, text: "First")
    )
    let submission = try #require(first.makeSubmission())
    let second = session(
      draft: CardEditDraft(displayID: cardID, kind: .text, text: "Second")
    )

    #expect(second.matches(submission) == false)
  }

  @Test("Kind changes retain saved location metadata")
  func preservesSavedLocationAcrossKindChanges() {
    let location = Coordinate(latitude: 35.6812, longitude: 139.7671)
    let draft = CardEditDraft(
      kind: .photo,
      photo: CapturedPhoto(imageData: Data([0x01]), pixelSize: .zero),
      location: location
    )
    let edit = session(draft: draft)

    #expect(
      draft.removeCurrentSpecializedContentReturningToText(
        preservesLocation: true
      )
    )
    draft.text = "Replacement body"
    edit.toggleComposerMode()

    #expect(draft.kind == .todo)
    #expect(draft.location == location)
  }

  private func session(draft: CardEditDraft) -> SavedEntryEditSession {
    SavedEntryEditSession(
      target: SavedEntryEditTarget(
        vaultID: VaultID(),
        cardID: draft.displayID,
        displaySummary: "Saved entry",
        draft: draft
      )
    )
  }
}
