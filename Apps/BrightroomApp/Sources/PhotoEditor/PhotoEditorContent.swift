//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import SwiftUI

/// The editor of one image: the image on a dark column, with a histogram and
/// a status badge over it and the filter strip under it; the editor's items
/// in the window's toolbar; and the adjustments in an inspector beside the
/// image.
///
/// The model holds the editor's state and makes every write. The editor
/// reports the binding's changes to it, so an outside change, such as the
/// window's undo, drops a value in progress, as leaving the screen does.
struct PhotoEditorContent: View {

  @Binding private var document: ImageEditorDocument
  private let previewSourceLoader: PreviewSourceLoader
  private let filterGroups: [FilterGroup]
  private let areAnimationsEnabled: Bool
  private let canvasCommands: CanvasCommands?

  /// The first model of the editor's identity (one per image) stays.
  @State private var model: PhotoEditorModel

  /// What the menu bar's `PhotoEditorCommands` act through, made with the
  /// first model.
  @State private var commandActions: PhotoEditorCommands.Editor.Actions

  init(
    document: Binding<ImageEditorDocument>,
    previewSourceLoader: PreviewSourceLoader,
    filterGroups: [FilterGroup]
  ) {
    self.init(
      document: document,
      previewSourceLoader: previewSourceLoader,
      filterGroups: filterGroups,
      model: PhotoEditorModel(documentAtStart: document.wrappedValue),
      areAnimationsEnabled: true,
      canvasCommands: nil
    )
  }

  /// Mounts the editor with `model`, so tests can drive it.
  ///
  /// - Parameters:
  ///   - areAnimationsEnabled: Whether the canvas animates its zooms; with
  ///     false, a zoom command reports its zoom before it returns.
  ///   - canvasCommands: The model's zoom commands; nil sends them to the
  ///     canvas.
  init(
    document: Binding<ImageEditorDocument>,
    previewSourceLoader: PreviewSourceLoader,
    filterGroups: [FilterGroup],
    model: PhotoEditorModel,
    areAnimationsEnabled: Bool,
    canvasCommands: CanvasCommands?
  ) {
    self._document = document
    self.previewSourceLoader = previewSourceLoader
    self.filterGroups = filterGroups
    self.areAnimationsEnabled = areAnimationsEnabled
    self.canvasCommands = canvasCommands
    self._model = State(initialValue: model)
    self._commandActions = State(initialValue: .init(model: model, document: document))
  }

  var body: some View {
    let isLoaded = previewSourceLoader.previewSource != nil
    let isInspectorPresented = model.selectedTool != nil

    VStack(spacing: 0) {
      // First, so the canvas keeps its place, and with it its zoom and its
      // caches, while the strip, the histogram and the inspector come and go.
      CanvasArea(
        model: model,
        document: $document,
        previewSourceLoader: previewSourceLoader,
        areAnimationsEnabled: areAnimationsEnabled,
        canvasCommands: canvasCommands
      )

      if model.isFilterStripVisible, filterGroups.hasFilters, let previewSource = previewSourceLoader.previewSource {
        FilterStrip(
          model: model,
          document: $document,
          groups: filterGroups.stripGroups,
          previewSource: previewSource
        )
      }
    }
    // The dark surround reaches under the toolbar but not under the
    // inspector's glass, which shows what lies behind it.
    .background(.background, ignoresSafeAreaEdges: .vertical)
    // The image column only: the toolbar and the inspector follow the
    // window's appearance.
    .environment(\.colorScheme, .dark)
    .frame(minWidth: 480, minHeight: 360)
    .toolbar {
      PhotoEditorToolbar(
        model: model,
        document: $document,
        previewSourceLoader: previewSourceLoader,
        hasFilters: filterGroups.hasFilters
      )
    }
    .background {
      PhotoEditorKeyCommands(model: model, isLoaded: isLoaded)

      HoldKeyMonitor(key: "m", isEnabled: isLoaded) { model.setHoldingOriginal($0) }

      focusedEditor
    }
    .inspector(isPresented: Binding { isInspectorPresented } set: { model.setInspectorPresented($0) }) {
      AdjustmentInspector(
        model: model,
        document: $document,
        isLoaded: isLoaded
      )
      // The inspector's views are hosted apart from the column's. It
      // publishes the editor too, an equal value, so the menu bar finds the
      // editor wherever focus is, however SwiftUI hosts the inspector.
      .background {
        focusedEditor
      }
      .inspectorColumnWidth(min: 280, ideal: 330, max: 420)
    }
    .onChange(of: document) { old, new in
      model.documentDidChange(from: old, to: new)
    }
    .onDisappear {
      model.editorDidDisappear()
    }
    // The canvas area shows the canvas only once the image has loaded, so the
    // editor starts the loader itself, and a loader that replaces it too.
    .task(id: ObjectIdentifier(previewSourceLoader)) {
      await previewSourceLoader.load()
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("image-editor")
  }

  /// Publishes the editor for its scene; the menu bar's `PhotoEditorCommands`
  /// find it through this.
  private var focusedEditor: some View {
    PhotoEditorCommands.FocusedEditor(
      actions: commandActions,
      document: $document,
      previewSourceLoader: previewSourceLoader,
      hasFilters: filterGroups.hasFilters
    )
  }
}

extension PhotoEditorContent {

  /// The canvas's name, which VoiceOver reads for the photo with the zoom as
  /// its value. Window tests find the canvas by it.
  static var canvasAccessibilityLabel: String {
    String(localized: "Photo", bundle: #bundle, comment: "What VoiceOver reads for the photo; it reads the zoom, such as 36%, as its value.")
  }

  /// The canvas, with the histogram over its top leading corner once the
  /// image has loaded and the status badge at its top centre. While the gray
  /// point is on, a click on the image samples it. Until the image has loaded
  /// it shows a progress indicator, and the editor's own message when the
  /// image cannot be loaded.
  ///
  /// A view of its own, so a drag re-evaluates it and not the editor around
  /// it. It asks for an analysis of what the canvas shows whenever that
  /// changes, and again when it appears, because leaving the screen stops
  /// the analysis.
  private struct CanvasArea: View {

    let model: PhotoEditorModel
    @Binding var document: ImageEditorDocument
    let previewSourceLoader: PreviewSourceLoader
    let areAnimationsEnabled: Bool
    let canvasCommands: CanvasCommands?

    var body: some View {
      let feature = model.canvasFeature(of: document)
      // Nothing to analyse while the histogram is hidden or the image has
      // not loaded.
      let request: PhotoEditorModel.AnalysisRequest? = if model.isHistogramVisible, let previewSource = previewSourceLoader.previewSource {
        PhotoEditorModel.AnalysisRequest(previewSource: previewSource, feature: feature)
      } else {
        nil
      }

      ImageEditorCanvasReader { canvas in
        ZStack(alignment: .topLeading) {
          switch previewSourceLoader.phase {
          case .loaded:
            ImageEditorCanvas(
              document: model.canvasBinding(for: $document),
              previewSourceLoader: previewSourceLoader,
              areAnimationsEnabled: areAnimationsEnabled
            )
            .displayedFeature(feature)
            .editingTarget(nil)
            // The photo keeps the column's margin at the fit.
            .fitMargin(12)
            .canvasAccessibilityLabel(PhotoEditorContent.canvasAccessibilityLabel)
            .onZoomChange { model.canvasDidReportZoom($0) }
            .onPointerChange { model.canvasDidReportPointer($0) }
            .pointSampling(grayPointSampling)
            // What the analysis, the gray point and the swatches render with:
            // they take the standard calculations, so the canvas does too.
            .adjustmentRendering(.standard)
          case .idle, .loading:
            ProgressView()
              .frame(maxWidth: .infinity, maxHeight: .infinity)
          case .failed:
            // Nothing to edit, and no action here: what comes next is the
            // window's, which can still open another image or close.
            ContentUnavailableView(
              String(localized: "The image could not be loaded", bundle: #bundle, comment: "Shown in place of the photo when its pixels cannot be decoded."),
              systemImage: "exclamationmark.triangle"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
          }

          if model.isHistogramVisible, previewSourceLoader.previewSource != nil {
            HistogramPanel(model: model)
              .padding(12)
              .allowsHitTesting(false)
          }
        }
        .overlay(alignment: .top) {
          StatusBadge(model: model)
        }
        .onAppear {
          // The zoom commands reach the canvas through the reader's proxy.
          model.canvasCommands = canvasCommands ?? CanvasCommands(canvas)
          model.requestAnalysis(request)
        }
        .onChange(of: request) { _, request in
          model.requestAnalysis(request)
        }
      }
    }

    /// Samples the gray point at a clicked point while it is on and the image
    /// has loaded; nil otherwise, so a click pans.
    private var grayPointSampling: (@MainActor (CGPoint) -> Void)? {
      guard
        model.grayPointSampling != .off,
        let previewSource = previewSourceLoader.previewSource
      else {
        return nil
      }
      let model = model
      let document = $document
      return { point in
        model.sampleGrayPoint(atOutputPoint: point, previewSource: previewSource, in: document)
      }
    }
  }
}
