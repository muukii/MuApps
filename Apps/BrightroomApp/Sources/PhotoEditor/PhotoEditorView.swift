//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomUI
import SwiftUI

/**
 The Brightroom app's photo editor: the image on a dark column, with a
 histogram over it and a filter strip under it, its adjustments or its crop
 panel in an inspector beside it, and its items in the window's toolbar.

 It edits an `ImageEditorDocument` the window owns, through a binding.

 - Each completed operation (a filter click, a slider drag or key press, a
   wheel drag, a section switched off or on, a reset, and in crop mode a
   guide resize, an image move once it rests, a run of arrow keys, a
   straighten edit, a turn, a crop reset or an aspect ratio that changes the
   crop) is written to the binding once; values in progress, such as a
   slider being dragged, are not. Every write changes the feature and is a
   step of the document's history. The editor never registers anything with
   an `UndoManager`, and never changes the document's source image. A window
   that registers each write with its undo manager, in the binding's setter,
   gets an undo action per write; AppKit groups the actions of one event, so
   writes made in one event undo together: a value in progress that an
   action writes first, such as a held slider key when Revert is clicked, or
   a crop operation in progress that an action has the canvas write first,
   is undone with that action.
 - Crop mode (the toolbar's Crop, C, or the Image menu's Crop) has the
   canvas edit the crop, with the crop panel in the inspector; Return,
   Escape, C, Crop again or Adjust leave it, and so does hiding the
   inspector. Meanwhile Show Original, zoom, the histogram, the filter strip
   and the gray point are off; the histogram and the filter strip come back
   as they were. Rotate Counterclockwise and Rotate Clockwise turn the output
   in either mode.
 - Revert to Original removes every adjustment, the filter, the painted blur
   and the vignette, and returns the crop to the whole image, level and
   unturned, with its aspect ratio unlocked; effects the document holds in
   `effects.custom` stay. Show Original shows that, in the current crop, and
   writes nothing.
 - Until the image has loaded, the image column shows a progress indicator,
   and a message if the image cannot be loaded; the toolbar and the
   inspector show meanwhile, with the controls that need the image disabled.
 - Show it as a window's root view: the inspector is then full height, with
   its own part of the toolbar, and the window's title and subtitle sit
   between the editor's items. A sheet has no window toolbar, so most of the
   editor's controls would not show in one.
 - Add `PhotoEditorCommands` and `InspectorCommands` to the scene's commands
   for the menu bar's items; the editor's keys work without them.
 - A document of another image gets an editor of its own: its preview, zoom,
   section switches and tool start afresh.
 */
public struct PhotoEditorView: View {

  @Binding private var document: ImageEditorDocument
  private let filterGroups: [FilterGroup]

  /// Creates the editor of `document`, with the presets of `filterGroups` in
  /// its filter strip. Preset ids must be unique across the groups: a
  /// selection is matched by id.
  public init(document: Binding<ImageEditorDocument>, filterGroups: [FilterGroup]) {
    self._document = document
    self.filterGroups = filterGroups
  }

  public var body: some View {
    // One loader per image, shared by the canvas, the swatches, the histogram
    // and the gray point, so the image is decoded once.
    PreviewSourceReader(source: document.source) { loader in
      // The reader already gives its content a new identity for another
      // image; this states that the model belongs to one image.
      PhotoEditorContent(
        document: $document,
        previewSourceLoader: loader,
        filterGroups: filterGroups
      )
      .id(document.source)
    }
  }
}
