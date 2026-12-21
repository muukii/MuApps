//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomUI
import SwiftUI

/// The editor's items in the window's toolbar, around the window's title and
/// subtitle. Leading: Show Original, Revert to Original and zoom. Trailing:
/// the tools, Adjust and Crop, which show the inspector, and More. In crop
/// mode Show Original, zoom and More's histogram and filter strip items are
/// disabled.
///
/// The content reads nothing itself: each item that reads the model, the
/// document or the loader is a view of its own, so a drag re-evaluates only
/// the items that show the value in progress.
struct PhotoEditorToolbar: ToolbarContent {

  private let model: PhotoEditorModel
  @Binding private var document: ImageEditorDocument
  private let previewSourceLoader: PreviewSourceLoader
  private let hasFilters: Bool

  /// `hasFilters` shows the filter strip's item in More.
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
      ToolToggles(model: model, document: $document, previewSourceLoader: previewSourceLoader)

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
  /// original, a held M included; a click sets the toggle's own state. It is
  /// disabled in crop mode.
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
      .disabled(model.canShowOriginal(isLoaded: previewSourceLoader.previewSource != nil) == false)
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
  /// zoom report, and are disabled in crop mode, where a pinch zooms the
  /// image under the crop guide.
  private struct ZoomControl: View {

    let model: PhotoEditorModel

    var body: some View {
      let zoom = model.viewerZoom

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
  /// controls. Deselecting Adjust hides the inspector; deselecting Crop
  /// leaves crop mode for the tool selected before it. Crop is enabled once
  /// the image has loaded. Adjust's tooltip names Control-Command-I outside
  /// crop mode only: the key shows and hides the inspector, which in crop
  /// mode is not what Adjust does.
  private struct ToolToggles: View {

    let model: PhotoEditorModel
    @Binding var document: ImageEditorDocument
    let previewSourceLoader: PreviewSourceLoader

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
      let selectedTool = model.selectedTool

      ForEach(PhotoEditorModel.Tool.allCases) { tool in
        let isSelected = Binding {
          selectedTool == tool
        } set: { isOn in
          withAnimation(reduceMotion ? nil : .default) {
            switch tool {
            case .adjust:
              model.select(isOn ? .adjust : nil, in: $document)
            case .crop:
              if isOn {
                model.enterCrop(in: $document)
              } else {
                model.leaveCrop()
              }
            }
          }
        }

        switch tool {
        case .adjust:
          Toggle(isOn: isSelected) {
            Label {
              Text("Adjust", bundle: #bundle, comment: "The toolbar's tool that shows the adjustments in the inspector, and its tooltip in crop mode.")
            } icon: {
              Image(systemName: "slider.horizontal.3")
            }
          }
          .toggleStyle(.button)
          .help(
            model.isCropping
              ? String(localized: "Adjust", bundle: #bundle, comment: "The toolbar's tool that shows the adjustments in the inspector, and its tooltip in crop mode.")
              : String(localized: "Adjust (⌃⌘I)", bundle: #bundle, comment: "The tooltip of the toolbar's Adjust tool outside crop mode, which names its key.")
          )
          .accessibilityIdentifier("image-editor.tool.adjust")
        case .crop:
          Toggle(isOn: isSelected) {
            Label {
              Text("Crop", bundle: #bundle, comment: "Crop mode, where the photo's crop is edited: the toolbar's tool and the Image menu item that enter and leave it, and the hidden button that Return presses to leave it.")
            } icon: {
              Image(systemName: "crop")
            }
          }
          .toggleStyle(.button)
          .help(String(localized: "Crop (C)", bundle: #bundle, comment: "The tooltip of the toolbar's Crop tool, which names its key."))
          .disabled(previewSourceLoader.previewSource == nil)
          .accessibilityIdentifier("image-editor.tool.crop")
        }
      }
    }
  }

  /// More: the item that shows and hides the histogram, and the filter
  /// strip's when there are presets, titled as in the View menu by what they
  /// do now (Hide Histogram while the histogram shows) and disabled in crop
  /// mode, which hides both; then Remove Filter while a preset is applied,
  /// one write, enabled once the image has loaded.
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
      let showsHistogram = model.showsHistogram
      let showsFilterStrip = model.showsFilterStrip

      Menu {
        Button(PhotoEditorCommands.histogramItemTitle(isVisible: showsHistogram)) {
          model.setHistogramVisible(showsHistogram == false)
        }
        .disabled(model.isCropping)

        if hasFilters {
          Button(PhotoEditorCommands.filterStripItemTitle(isVisible: showsFilterStrip)) {
            model.setFilterStripVisible(showsFilterStrip == false)
          }
          .disabled(model.isCropping)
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
