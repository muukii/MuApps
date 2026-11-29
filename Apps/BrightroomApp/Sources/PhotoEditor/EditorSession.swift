//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomParametric
import BrightroomUI

/// What the editor writes to the window's binding, and when, kept apart from
/// the views so it can be tested without a window.
///
/// - Every write changes the edit: the feature, or a RAW photo's development.
///   A completed operation produces one write, and a write that would only
///   change the history is never made, so a window that registers an undo
///   action per write never gets one that changes nothing visible. (AppKit
///   groups the actions of one event, so a live value an action writes first
///   undoes together with that action.)
/// - Every write commits the document before applying its change, so each
///   write is a step of the document's history, which keeps the feature and
///   the development together: one undo of an Exposure write on a RAW photo
///   restores its development. The inspector stays open beside the image, so
///   the steps are operations, not tool visits. The last write stays
///   uncommitted until the next one; `undo()` treats it as a step. Every write
///   is a step, so a long session reaches `History.limit` sooner than with
///   coarser steps.
/// - A slider drag is shown through `liveEdit` and written once when the drag
///   ends.
///
/// A session belongs to the image of its source. A document of another image
/// restarts it, dropping the live value (`noteDocument(_:)`).
struct EditorSession: Equatable {

  /// The image whose documents the session writes.
  private(set) var source: SourceImage

  /// The edit a control shows while it is being dragged, not yet written to
  /// the document. nil when nothing is in progress.
  private(set) var liveEdit: PhotoEdit?

  init(source: SourceImage) {
    self.source = source
  }

  /// The edit the canvas and the controls show.
  func displayedEdit(of document: ImageEditorDocument) -> PhotoEdit {
    liveEdit ?? document.edit
  }

  /// The feature of `displayedEdit(of:)`.
  func displayedFeature(of document: ImageEditorDocument) -> ImageEditorFeature {
    displayedEdit(of: document).feature
  }

  /// Shows `change` applied over the displayed edit, without writing it.
  /// `liveEdit` is nil when the result equals the document's edit.
  mutating func previewEdit(
    over document: ImageEditorDocument,
    change: (inout PhotoEdit) -> Void
  ) {
    var edit = displayedEdit(of: document)
    change(&edit)
    liveEdit = edit == document.edit ? nil : edit
  }

  /// Drops the value shown by a control in progress, for example because
  /// the document changed from outside (an undo) while dragging.
  mutating func discardLiveEdit() {
    liveEdit = nil
  }

  /// The document to write after a completed operation, or nil when the
  /// operation leaves the edit unchanged: an equal write would still
  /// invalidate the window, and a write that changes only the history would
  /// register an undo action that changes nothing visible.
  ///
  /// The value shown by a control in progress is applied, then `change`,
  /// which changes the edit only. The live value is consumed.
  mutating func document(
    after document: ImageEditorDocument,
    change: (inout ImageEditorDocument) -> Void = { _ in }
  ) -> ImageEditorDocument? {
    // A live value belongs to the image it was shown over.
    noteDocument(document)
    let liveEdit = self.liveEdit
    self.liveEdit = nil
    return write(over: document) { next in
      if let liveEdit {
        next.edit = liveEdit
      }
      change(&next)
    }
  }

  /// The document to write for a change the canvas made, or nil when the
  /// feature is unchanged.
  ///
  /// - Parameter changed: The binding's document with the canvas change
  ///   applied; only its feature is taken. A value in progress on a control
  ///   is kept for the control.
  mutating func document(
    afterCanvasChange changed: ImageEditorDocument,
    over document: ImageEditorDocument
  ) -> ImageEditorDocument? {
    write(over: document) { $0.feature = changed.feature }
  }

  /// The document to write for a reset to `edit`, a step of its own, or nil
  /// when `document` already has that edit. A value shown by a control in
  /// progress is dropped: the reset replaces it.
  mutating func document(
    afterResetTo edit: PhotoEdit,
    of document: ImageEditorDocument
  ) -> ImageEditorDocument? {
    liveEdit = nil
    return write(over: document) { $0.edit = edit }
  }

  /// Keeps the session for a document of its image, and restarts it, without
  /// a live value, for a document of another image, which the editor now
  /// edits from its current state.
  mutating func noteDocument(_ document: ImageEditorDocument) {
    guard document.source != source else {
      return
    }
    self = EditorSession(source: document.source)
  }

  /// Applies `change` over `document` after committing it, so the document's
  /// uncommitted changes, if any, become a step of their own.
  private mutating func write(
    over document: ImageEditorDocument,
    change: (inout ImageEditorDocument) -> Void
  ) -> ImageEditorDocument? {
    // A rebinding can reach a write before `onChange` reports it.
    noteDocument(document)
    var next = document
    next.commit()
    change(&next)
    guard next.edit != document.edit else {
      return nil
    }
    return next
  }
}
