//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomUI
import SwiftUI

/// The editor's items in the window's toolbar, around the window's title and
/// subtitle. Leading: Show Original, Revert to Original and zoom. Trailing:
/// the tools, which show the inspector, and More.
///
/// The content reads nothing itself: each item that reads the model, the
/// document or the loader is a view of its own, so a drag re-evaluates only
/// the items that show the value in progress.
struct PhotoEditorToolbar: ToolbarContent {

  private let model: PhotoEditorModel
  @Binding private var document: ImageEditorDocument
  private let previewSourceLoader: PreviewSourceLoader
  private let hasFilters: Bool

  /// `hasFilters` shows Show Filters in More.
  init(
    model: PhotoEditorModel,
    document: Binding<ImageEditorDocument>,
    previewSourceLoader: PreviewSourceLoader,
    hasFilters: Bool
  ) {
    self.model = model
    self._document = document
    self.previewSourceLoader = previewSourceLoader
    self.hasFilters = hasFilters
  }

  var body: some ToolbarContent {
    ToolbarItemGroup(placement: .navigation) {
      CompareToggle(model: model, previewSourceLoader: previewSourceLoader)

      RevertButton(model: model, document: $document, previewSourceLoader: previewSourceLoader)

      ZoomControl(model: model)
    }

    ToolbarItemGroup(placement: .primaryAction) {
      ToolToggles(model: model)

      MoreMenu(
        model: model,
        document: $document,
        previewSourceLoader: previewSourceLoader,
        hasFilters: hasFilters
      )
    }
  }
}

extension PhotoEditorToolbar {

  /// Show Original: the canvas shows what Revert to Original restores, in the
  /// current crop, until the toggle or an edit ends it. Holding M does the
  /// same while it is held. The toggle shows on whenever the canvas shows the
  /// original, a held M included; a click sets the toggle's own state.
  private struct CompareToggle: View {

    let model: PhotoEditorModel
    let previewSourceLoader: PreviewSourceLoader

    var body: some View {
      let showsOriginal = model.showsOriginal

      Toggle(isOn: Binding { showsOriginal } set: { model.setComparing($0) }) {
        Label {
          Text("Show Original", bundle: #bundle, comment: "Shows the photo without its edits, in its current crop: the toolbar toggle and the View menu item.")
        } icon: {
          Image(systemName: "square.filled.and.line.vertical.and.square")
        }
      }
      .toggleStyle(.button)
      .help(String(localized: "Show Original (hold M)", bundle: #bundle, comment: "The tooltip of the toolbar's Show Original toggle, which names the key that shows the original while it is held."))
      .disabled(previewSourceLoader.previewSource == nil)
      .accessibilityIdentifier("image-editor.compare")
    }
  }

  /// Revert to Original, enabled once the image has loaded while an effect
  /// shows or the crop differs from the whole image.
  private struct RevertButton: View {

    let model: PhotoEditorModel
    @Binding var document: ImageEditorDocument
    let previewSourceLoader: PreviewSourceLoader

    var body: some View {
      let isLoaded = previewSourceLoader.previewSource != nil

      Button {
        model.revertToOriginal(in: $document)
      } label: {
        Text("Revert to Original", bundle: #bundle, comment: "Removes every edit of the photo and returns its crop to the whole photo: the toolbar button and the Image menu item.")
      }
      .disabled(model.canRevert(document, isLoaded: isLoaded) == false)
      .accessibilityIdentifier("image-editor.revert")
    }
  }

  /// Zoom out, a slider from the fit to the largest zoom, and zoom in. The
  /// buttons zoom by a factor of two, as Command-minus and Command-plus do,
  /// and the slider zooms at once. All three wait for the canvas's first
  /// zoom report.
  private struct ZoomControl: View {

    let model: PhotoEditorModel

    var body: some View {
      let zoom = model.zoom

      // A borderless button is otherwise only as large as its glyph, so
      // each takes a 24 × 24 target.
      HStack(spacing: 4) {
        Button {
          model.zoomOut()
        } label: {
          Label {
            Text("Zoom Out", bundle: #bundle, comment: "Zooms out of the photo: the toolbar button and the View menu item.")
          } icon: {
            Image(systemName: "minus")
          }
          .frame(width: 24, height: 24)
          .contentShape(Rectangle())
        }
        .help(String(localized: "Zoom Out (⌘−)", bundle: #bundle, comment: "The tooltip of the toolbar's Zoom Out button, which names its key."))
        .disabled(zoom?.isFitted ?? true)

        Slider(
          value: Binding { zoom?.fraction ?? 0 } set: { model.setZoomFraction($0) },
          in: 0...1
        )
        .controlSize(.mini)
        .frame(width: 90)
        .disabled(zoom == nil)
        .accessibilityLabel(String(localized: "Zoom", bundle: #bundle, comment: "What VoiceOver reads for the toolbar's zoom slider."))
        // Device pixels per pixel of the output, such as "36%".
        .accessibilityValue(zoom?.percent.formatted(.percent) ?? "")
        .accessibilityIdentifier("image-editor.zoom")

        Button {
          model.zoomIn()
        } label: {
          Label {
            Text("Zoom In", bundle: #bundle, comment: "Zooms in on the photo: the toolbar button and the View menu item.")
          } icon: {
            Image(systemName: "plus")
          }
          .frame(width: 24, height: 24)
          .contentShape(Rectangle())
        }
        .help(String(localized: "Zoom In (⌘+)", bundle: #bundle, comment: "The tooltip of the toolbar's Zoom In button, which names its key."))
        .disabled(zoom?.isAtMaximum ?? true)
      }
      .labelStyle(.iconOnly)
      .buttonStyle(.borderless)
    }
  }

  /// A toggle for each tool: selecting one shows the inspector with its
  /// controls, and deselecting it hides the inspector.
  private struct ToolToggles: View {

    let model: PhotoEditorModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
      let selectedTool = model.selectedTool

      ForEach(PhotoEditorModel.Tool.allCases) { tool in
        let isSelected = Binding {
          selectedTool == tool
        } set: { isOn in
          withAnimation(reduceMotion ? nil : .default) {
            if isOn {
              model.select(tool)
            } else {
              model.select(nil)
            }
          }
        }

        switch tool {
        case .adjust:
          Toggle(isOn: isSelected) {
            Label {
              Text("Adjust", bundle: #bundle, comment: "The toolbar's tool that shows the adjustments in the inspector.")
            } icon: {
              Image(systemName: "slider.horizontal.3")
            }
          }
          .toggleStyle(.button)
          .help(String(localized: "Adjust (⌃⌘I)", bundle: #bundle, comment: "The tooltip of the toolbar's Adjust tool, which names its key."))
          .accessibilityIdentifier("image-editor.tool.adjust")
        }
      }
    }
  }

  /// More: Show Histogram, and Show Filters when there are presets; then
  /// Remove Filter while a preset is applied, one write, enabled once the
  /// image has loaded.
  private struct MoreMenu: View {

    let model: PhotoEditorModel
    @Binding var document: ImageEditorDocument
    let previewSourceLoader: PreviewSourceLoader
    let hasFilters: Bool

    var body: some View {
      // The document's preset, not the value in progress: a drag does not
      // change it.
      let hasPreset = document.feature.effects.preset != nil
      let isLoaded = previewSourceLoader.previewSource != nil
      let isHistogramVisible = model.isHistogramVisible
      let isFilterStripVisible = model.isFilterStripVisible

      Menu {
        Toggle(isOn: Binding { isHistogramVisible } set: { model.setHistogramVisible($0) }) {
          Text("Show Histogram", bundle: #bundle, comment: "Shows the histogram over the photo: the More menu item and the View menu item.")
        }

        if hasFilters {
          Toggle(isOn: Binding { isFilterStripVisible } set: { model.setFilterStripVisible($0) }) {
            Text("Show Filters", bundle: #bundle, comment: "Shows the strip of filter presets under the photo: the More menu item and the View menu item.")
          }
        }

        if hasPreset {
          Divider()

          Button {
            model.selectPreset(nil, in: $document)
          } label: {
            Text("Remove Filter", bundle: #bundle, comment: "Removes the photo's filter preset: the More menu item and the Image menu item.")
          }
          .disabled(model.canRemoveFilter(document, isLoaded: isLoaded) == false)
        }
      } label: {
        Label {
          Text("More", bundle: #bundle, comment: "The toolbar menu of the histogram, the filter strip and Remove Filter.")
        } icon: {
          Image(systemName: "ellipsis.circle")
        }
      }
      .menuIndicator(.visible)
      .help(String(localized: "More", bundle: #bundle, comment: "The toolbar menu of the histogram, the filter strip and Remove Filter."))
      .accessibilityIdentifier("image-editor.more")
    }
  }
}
