//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomUI
import SwiftUI

/**
 The editor's commands in the menu bar. Add them to the scene that shows
 `PhotoEditorView`, beside the system's `InspectorCommands`:

 ```swift
 WindowGroup {
   ContentView()
 }
 .commands {
   InspectorCommands()
   PhotoEditorCommands()
 }
 ```

 - The View menu gets Zoom In (Command-plus; the editor's window also takes
   Command-equals), Zoom Out (Command-minus), Zoom to Fit (Command-0), Show
   Original, which shows a checkmark while it is on, and the items that show
   and hide the histogram and the filter strip. Their titles say what they
   do now, as the HIG asks of show and hide items: Hide Histogram while the
   histogram shows, Show Histogram while it is hidden, and Hide Filters and
   Show Filters likewise. `InspectorCommands` adds Show Inspector and Hide
   Inspector (Control-Command-I), which shows and hides the editor's
   inspector. These commands leave that item to it, because a scene that
   adds `InspectorCommands` twice shows the item twice.
 - A new Image menu gets Crop (C), which shows a checkmark in crop mode,
   Rotate Counterclockwise (Command-R) and Rotate Clockwise
   (Option-Command-R), as in Photos, and Reset Crop, as the crop panel has;
   then Revert to Original, Reset Adjustments, Reset Section (a submenu of
   the sections, as the inspector's footer has), Remove Filter, and White
   Balance Selector, the Color card's eyedropper, which shows a checkmark
   while it is on. The menu bar lists them although the toolbar and the
   inspector have them too, so the keyboard reaches them all.
 - In crop mode the zoom items, Show Original, the histogram's and the
   filter strip's items and White Balance Selector are disabled: the canvas
   edits the crop, and the histogram and the filter strip are hidden,
   keeping their state for afterwards.
 - The items act on the editor in the key window, wherever focus is in it,
   through the actions of the editor's own controls. Each is enabled when
   its control is, and Zoom to Fit when Zoom Out is. Without an editor in
   the key window, they are disabled.
 - The editor's keys work without these commands. With them, the editor's
   window takes each key before the menu bar does, so a key runs its
   command once. C is the editor window's own key, which in that window
   leaves text being edited alone; the menu shows it. A C typed in another
   window of the app reaches the menu bar's Crop unguarded.
 */
public struct PhotoEditorCommands: Commands {

  @FocusedValue(\.photoEditor) private var editor

  public init() {}

  public var body: some Commands {
    // After the toolbar's items and before the sidebar's, where
    // `InspectorCommands` puts its inspector item.
    CommandGroup(after: .toolbar) {
      Button {
        editor?.actions.zoomIn()
      } label: {
        Text("Zoom In", bundle: #bundle, comment: "Zooms in on the photo: the toolbar button and the View menu item.")
      }
      .keyboardShortcut("+", modifiers: .command)
      .disabled(editor?.canZoomIn != true)

      Button {
        editor?.actions.zoomOut()
      } label: {
        Text("Zoom Out", bundle: #bundle, comment: "Zooms out of the photo: the toolbar button and the View menu item.")
      }
      .keyboardShortcut("-", modifiers: .command)
      .disabled(editor?.canZoomOut != true)

      Button {
        editor?.actions.zoomToFit()
      } label: {
        Text("Zoom to Fit", bundle: #bundle, comment: "The View menu item that zooms the photo to fit the window.")
      }
      .keyboardShortcut("0", modifiers: .command)
      .disabled(editor?.canZoomOut != true)

      Divider()

      Toggle(
        isOn: Binding {
          editor?.showsOriginal ?? false
        } set: {
          editor?.actions.setComparing($0)
        }
      ) {
        Text("Show Original", bundle: #bundle, comment: "Shows the photo without its edits, in its current crop: the toolbar toggle and the View menu item.")
      }
      .disabled(editor?.canShowOriginal != true)

      Button(Self.histogramItemTitle(isVisible: editor?.isHistogramVisible ?? false)) {
        editor?.toggleHistogram()
      }
      .disabled(editor?.canToggleHistogram != true)

      Button(Self.filterStripItemTitle(isVisible: editor?.isFilterStripVisible ?? false)) {
        editor?.toggleFilterStrip()
      }
      .disabled(editor?.canToggleFilterStrip != true)
    }

    CommandMenu(Text("Image", bundle: #bundle, comment: "The menu bar's menu of Crop, the rotations, Reset Crop, Revert to Original, Reset Adjustments, Reset Section, Remove Filter and White Balance Selector.")) {
      // The editor's window takes a plain C itself (`KeyPressMonitor`), so
      // the item's key never reaches the menu bar from that window; it shows
      // the key. The monitor guards no other window.
      Toggle(
        isOn: Binding {
          editor?.isCropping ?? false
        } set: {
          editor?.actions.setCropping($0)
        }
      ) {
        Text("Crop", bundle: #bundle, comment: "Crop mode, where the photo's crop is edited: the toolbar's tool and the Image menu item that enter and leave it, and the hidden button that Return presses to leave it.")
      }
      .keyboardShortcut("c", modifiers: [])
      .disabled(editor?.canCrop != true)

      Button {
        editor?.actions.rotate(.counterclockwise)
      } label: {
        Text("Rotate Counterclockwise", bundle: #bundle, comment: "The Image menu item that turns the photo a quarter counterclockwise.")
      }
      .keyboardShortcut("r", modifiers: .command)
      .disabled(editor?.canRotate != true)

      Button {
        editor?.actions.rotate(.clockwise)
      } label: {
        Text("Rotate Clockwise", bundle: #bundle, comment: "The Image menu item that turns the photo a quarter clockwise.")
      }
      .keyboardShortcut("r", modifiers: [.option, .command])
      .disabled(editor?.canRotate != true)

      // Enabled as the crop panel's button is.
      Button {
        editor?.actions.resetCrop()
      } label: {
        Text("Reset Crop", bundle: #bundle, comment: "Returns the crop to the whole photo, level and unturned, and unlocks its aspect ratio: the crop panel's button and the Image menu item.")
      }
      .disabled(editor?.canResetCrop != true)

      Divider()

      Button {
        editor?.actions.revertToOriginal()
      } label: {
        Text("Revert to Original", bundle: #bundle, comment: "Removes every edit of the photo and returns its crop to the whole photo: the toolbar button and the Image menu item.")
      }
      .disabled(editor?.canRevert != true)

      Button {
        editor?.actions.resetAdjustments()
      } label: {
        Text("Reset Adjustments", bundle: #bundle, comment: "The Image menu item that returns every adjustment to neutral, as the inspector's Reset button does.")
      }
      .disabled(editor?.canResetAdjustments != true)

      // Enabled as the inspector footer's menu and its items are.
      Menu {
        ForEach(AdjustmentSection.allCases) { section in
          Button(section.title) {
            editor?.actions.resetSection(section)
          }
          .disabled(editor?.canReset(section) != true)
        }
      } label: {
        Text("Reset Section", bundle: #bundle, comment: "The menu that resets one section of the adjustments: beside the inspector's Reset button, and in the Image menu.")
      }
      .disabled(editor?.canResetSection != true)

      Divider()

      Button {
        editor?.actions.removeFilter()
      } label: {
        Text("Remove Filter", bundle: #bundle, comment: "Removes the photo's filter preset: the More menu item and the Image menu item.")
      }
      .disabled(editor?.canRemoveFilter != true)

      Divider()

      Toggle(
        isOn: Binding {
          editor?.isSamplingGrayPoint ?? false
        } set: {
          editor?.actions.setGrayPointSampling($0)
        }
      ) {
        Text("White Balance Selector", bundle: #bundle, comment: "The eyedropper that sets the white balance from a neutral area the user clicks in the photo, as Lightroom's White Balance Selector: what VoiceOver reads for it in the inspector's Color card, and the Image menu item that turns it on and off.")
      }
      .disabled(editor?.canSampleGrayPoint != true)
    }
  }
}

extension PhotoEditorCommands {

  /// The title of the item that shows and hides the histogram, in the View
  /// menu and in the toolbar's More menu: what the item does now, as the HIG
  /// asks of show and hide items.
  static func histogramItemTitle(isVisible: Bool) -> String {
    if isVisible {
      String(localized: "Hide Histogram", bundle: #bundle, comment: "Hides the histogram over the photo: the View menu item and the toolbar's More menu item while the histogram shows.")
    } else {
      String(localized: "Show Histogram", bundle: #bundle, comment: "Shows the histogram over the photo: the View menu item and the toolbar's More menu item while the histogram is hidden.")
    }
  }

  /// The title of the item that shows and hides the filter strip, in the
  /// View menu and in the toolbar's More menu: what the item does now, as
  /// the HIG asks of show and hide items.
  static func filterStripItemTitle(isVisible: Bool) -> String {
    if isVisible {
      String(localized: "Hide Filters", bundle: #bundle, comment: "Hides the strip of filter presets under the photo: the View menu item and the toolbar's More menu item while the strip shows.")
    } else {
      String(localized: "Show Filters", bundle: #bundle, comment: "Shows the strip of filter presets under the photo: the View menu item and the toolbar's More menu item while the strip is hidden.")
    }
  }
}

extension PhotoEditorCommands {

  /// An editor as its commands see it: which items are enabled, which show
  /// a checkmark, what the show and hide items read, and what the items do.
  /// `FocusedEditor` publishes it for the editor's scene.
  ///
  /// Values with the same states and the same actions are equal, so an
  /// update that changes no item, such as a step of a slider drag, leaves
  /// the menu bar alone.
  struct Editor: Equatable {

    /// Acts on one editor as its controls do, through the binding of the
    /// editor's latest update. Equal only to itself.
    @MainActor
    final class Actions: Equatable {

      let model: PhotoEditorModel
      var document: Binding<ImageEditorDocument>

      init(model: PhotoEditorModel, document: Binding<ImageEditorDocument>) {
        self.model = model
        self.document = document
      }

      nonisolated static func == (lhs: Actions, rhs: Actions) -> Bool {
        lhs === rhs
      }

      func zoomIn() {
        model.zoomIn()
      }

      func zoomOut() {
        model.zoomOut()
      }

      func zoomToFit() {
        model.zoomToFit()
      }

      /// Show Original, as the toolbar's toggle turns it on and off.
      func setComparing(_ comparing: Bool) {
        model.setComparing(comparing)
      }

      func setHistogramVisible(_ visible: Bool) {
        model.setHistogramVisible(visible)
      }

      func setFilterStripVisible(_ visible: Bool) {
        model.setFilterStripVisible(visible)
      }

      /// Crop, as the toolbar's Crop tool enters and leaves crop mode.
      func setCropping(_ isCropping: Bool) {
        if isCropping {
          model.enterCrop(in: document)
        } else {
          model.leaveCrop()
        }
      }

      /// Rotate Counterclockwise and Rotate Clockwise, as the crop panel's
      /// Rotate Left and Rotate Right; outside crop mode too.
      func rotate(_ direction: PhotoEditorModel.RotationDirection) {
        model.rotate(direction, in: document)
      }

      /// Reset Crop, as the crop panel's button resets the crop.
      func resetCrop() {
        model.resetCrop()
      }

      func revertToOriginal() {
        model.revertToOriginal(in: document)
      }

      func resetAdjustments() {
        model.resetAdjustments(in: document)
      }

      /// Reset Section's item for `section`, as the inspector footer's menu
      /// resets it.
      func resetSection(_ section: AdjustmentSection) {
        model.resetSection(section, in: document)
      }

      func removeFilter() {
        model.selectPreset(nil, in: document)
      }

      /// White Balance Selector, as the Color card's eyedropper turns it on
      /// and off.
      func setGrayPointSampling(_ isOn: Bool) {
        if isOn {
          model.beginGrayPointSampling()
        } else {
          model.cancelGrayPointSampling()
        }
      }
    }

    /// Zoom In: the canvas reported a zoom below the largest; never in crop
    /// mode.
    let canZoomIn: Bool
    /// Zoom Out, and Zoom to Fit: the canvas is zoomed in from the fit; never
    /// in crop mode.
    let canZoomOut: Bool
    /// Show Original is enabled: the image has loaded, outside crop mode.
    let canShowOriginal: Bool
    /// Whether the canvas shows the original, from the toggle or a held M.
    let showsOriginal: Bool
    /// Whether the histogram shows; not in crop mode.
    let isHistogramVisible: Bool
    /// The histogram's item is enabled: outside crop mode.
    let canToggleHistogram: Bool
    /// There are presets, so the editor has a filter strip.
    let hasFilters: Bool
    /// Whether the filter strip shows; not in crop mode.
    let isFilterStripVisible: Bool
    /// The filter strip's item is enabled: there are presets, outside crop
    /// mode.
    let canToggleFilterStrip: Bool
    /// Whether the editor is in crop mode, which Crop's checkmark shows.
    let isCropping: Bool
    /// Crop is enabled: the image has loaded.
    let canCrop: Bool
    /// The rotations are enabled: the image has loaded.
    let canRotate: Bool
    /// Reset Crop is enabled as the crop panel's button is: in crop mode,
    /// once the image has loaded, while the crop differs from the whole
    /// image or its aspect ratio is locked.
    let canResetCrop: Bool
    let canRevert: Bool
    let canResetAdjustments: Bool
    /// The sections Reset Section can reset; none until the image has loaded.
    let resettableSections: Set<AdjustmentSection>
    let canRemoveFilter: Bool
    /// White Balance Selector is enabled: the image has loaded, outside crop
    /// mode.
    let canSampleGrayPoint: Bool
    /// Whether the gray point is on: waiting for a click, solving one, or
    /// showing why one gave no white balance.
    let isSamplingGrayPoint: Bool
    let actions: Actions

    func canReset(_ section: AdjustmentSection) -> Bool {
      resettableSections.contains(section)
    }

    /// Reset Section is enabled while one of its items is.
    var canResetSection: Bool {
      resettableSections.isEmpty == false
    }

    /// Hides the histogram while it shows, and shows it while it is hidden,
    /// as the item's title says.
    @MainActor
    func toggleHistogram() {
      actions.setHistogramVisible(isHistogramVisible == false)
    }

    /// Hides the filter strip while it shows, and shows it while it is
    /// hidden, as the item's title says.
    @MainActor
    func toggleFilterStrip() {
      actions.setFilterStripVisible(isFilterStripVisible == false)
    }

    /// The states of the editor of `actions` over `document`, read as the
    /// editor's controls read them.
    @MainActor
    init(actions: Actions, document: ImageEditorDocument, isLoaded: Bool, hasFilters: Bool) {
      let model = actions.model
      let zoom = model.viewerZoom

      self.canZoomIn = zoom.map { $0.isAtMaximum == false } ?? false
      self.canZoomOut = zoom.map { $0.isFitted == false } ?? false
      self.canShowOriginal = model.canShowOriginal(isLoaded: isLoaded)
      self.showsOriginal = model.showsOriginal
      self.isHistogramVisible = model.showsHistogram
      self.canToggleHistogram = model.isCropping == false
      self.hasFilters = hasFilters
      self.isFilterStripVisible = hasFilters && model.showsFilterStrip
      self.canToggleFilterStrip = hasFilters && model.isCropping == false
      self.isCropping = model.isCropping
      self.canCrop = isLoaded
      self.canRotate = isLoaded
      self.canResetCrop = isLoaded && model.isCropping && model.canResetCrop(in: document)
      self.canRevert = model.canRevert(document, isLoaded: isLoaded)
      self.canResetAdjustments = isLoaded && model.canResetAdjustments(in: document)
      self.resettableSections = if isLoaded {
        Set(AdjustmentSection.allCases.filter { model.canReset($0, in: document) })
      } else {
        []
      }
      self.canRemoveFilter = model.canRemoveFilter(document, isLoaded: isLoaded)
      self.canSampleGrayPoint = model.canSampleGrayPoint(isLoaded: isLoaded)
      self.isSamplingGrayPoint = model.grayPointSampling != .off
      self.actions = actions
    }
  }

  /// Publishes the editor for its scene, so the commands follow it and act
  /// on it whichever view of the window has focus.
  ///
  /// A view of its own: what changes during a drag re-evaluates it alone,
  /// and the value it publishes changes only when an item's state does.
  struct FocusedEditor: View {

    private let actions: Editor.Actions
    @Binding private var document: ImageEditorDocument
    private let previewSourceLoader: PreviewSourceLoader
    private let hasFilters: Bool

    /// `actions` is the editor's one instance, so every view that publishes
    /// the editor publishes equal values; each update hands it the current
    /// binding.
    init(
      actions: Editor.Actions,
      document: Binding<ImageEditorDocument>,
      previewSourceLoader: PreviewSourceLoader,
      hasFilters: Bool
    ) {
      self.actions = actions
      self._document = document
      self.previewSourceLoader = previewSourceLoader
      self.hasFilters = hasFilters
    }

    var body: some View {
      let _ = actions.document = $document

      Color.clear
        .frame(width: 0, height: 0)
        .focusedSceneValue(
          \.photoEditor,
          Editor(
            actions: actions,
            document: document,
            isLoaded: previewSourceLoader.previewSource != nil,
            hasFilters: hasFilters
          )
        )
    }
  }
}

extension FocusedValues {

  /// The editor in the focused scene, which `PhotoEditorCommands` acts on.
  @Entry var photoEditor: PhotoEditorCommands.Editor?
}
