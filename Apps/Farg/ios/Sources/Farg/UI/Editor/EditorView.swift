//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import FargMedia
import FargMotionBlur
import Foundation
import MuComponents
import Photos
import PhotosUI
import StateGraph
import SwiftUI
import ToneCurveUI
import UniformTypeIdentifiers

/// Authors one shared color-grade recipe over an ordered collection of videos.
struct EditorView: View {

  @Environment(EditorViewModel.self) private var viewModel
  let exports: BackgroundExportCoordinator
  let onFinishEditing: @MainActor @Sendable () -> Void

  @State private var pickerItems: [PhotosPickerItem] = []
  @State private var isPhotosPickerPresented = false
  @State private var isVideoFileImporterPresented = false
  @State private var defaultVideoFolderAccess: DefaultVideoFolderAccess?
  @State private var isSettingsPresented = false
  @State private var videoInformationPresentation: VideoInformationPresentation?
  @State private var selectedEffect: EditorEffectTab = .look
  @State private var exportSession: VideoExportSessionModel?
  @State private var isLUTDiagnosticsPresented = false
  @State private var errorMessage: String?
  @State private var videoLoadRequestID: UUID?
  @State private var videoLoadTask: Task<Void, Never>?

  private var library: LUTLibrary { viewModel.library }
  private var defaultVideoFolder: DefaultVideoFolderStore {
    viewModel.defaultVideoFolder
  }
  private var previewSamples: LUTPreviewSampleLibrary {
    viewModel.previewSamples
  }
  private var preview: VideoPreviewModel { viewModel.preview }
  private var lutPreviewModels: LUTPreviewModelStore {
    viewModel.lutPreviewModels
  }

  private var isErrorPresented: Binding<Bool> {
    Binding(
      get: { errorMessage != nil },
      set: { isPresented in
        if isPresented == false {
          errorMessage = nil
        }
      }
    )
  }

  var body: some View {
    presentedEditor
  }

  /// Keeps the stable editor chrome separate from its observation and
  /// presentation layers so Swift can type-check each modifier group quickly.
  private var coreEditor: some View {
    editorLayout
      .environment(lutPreviewModels)
      .background(
        Rectangle()
          .foregroundStyle(.background.secondary)
          .ignoresSafeArea()
      )
      .modifier(
        EditorToolbarModifier(
          onDiscard: finishEditing,
          onShowSettings: { isSettingsPresented = true },
          onShowVideoInformation: showSelectedVideoInformation,
          onShowLUTDiagnostics: {
            isLUTDiagnosticsPresented = true
          },
          onExport: startExport
        )
      )
  }

  private var mediaObservedEditor: some View {
    coreEditor
      .onAppear {
        reloadPreview()
      }
      .onChange(of: pickerItems) { _, items in loadPickedPhotos(items) }
  }

  private var adjustmentObservedEditor: some View {
    mediaObservedEditor
      .onChange(of: preview.renderingErrorMessage) { _, message in
        if let message {
          errorMessage = message
        }
      }
  }

  private var previewObservedEditor: some View {
    adjustmentObservedEditor
      .onChange(of: preview.lutPreviewSource?.id, initial: true) { _, _ in
        viewModel.updateLUTPreviewContext(for: viewModel.previewRenderPlan)
      }
      .graphTracking(id: ObjectIdentifier(viewModel)) {
        var previousPlan: EditorPreviewRenderPlan?
        withGraphTrackingMap(
          { viewModel.previewRenderPlan },
          onChange: { plan in
            let oldPlan = previousPlan

            let sourceChanged =
              oldPlan?.clipInput?.source?.id
              != plan.clipInput?.source?.id
            let change =
              oldPlan.map {
                plan.recipeChange(comparedTo: $0)
              } ?? .complete

            if oldPlan == nil
              || oldPlan?.libraryRevision != plan.libraryRevision
            {
              viewModel.synchronizeLUTPreviewModels(for: plan)
            } else {
              viewModel.updateLUTPreviewContext(for: plan)
            }

            if let message = viewModel.applyPreviewRenderPlan(
              plan,
              sourceChanged: sourceChanged,
              change: change
            ) {
              errorMessage = message
            }

            // Reconcile after the graph callback returns. A synchronized LUT
            // may invalidate the selected ID, and mutating a node synchronously
            // from its own tracking callback would suppress re-registration.
            if oldPlan?.libraryRevision != plan.libraryRevision {
              Task { @MainActor in
                viewModel.reconcileSelectedLUTs()
              }
            }

            previousPlan = plan
          }
        )
      }
  }

  private var presentedEditor: some View {
    previewObservedEditor
      .sheet(isPresented: $isSettingsPresented) {
        FargSettingsView(
          library: library,
          defaultVideoFolder: defaultVideoFolder,
          previewSamples: previewSamples
        )
        .tint(.accentColor)
      }
      .sheet(item: $videoInformationPresentation) { presentation in
        VideoInformationView(
          displayName: presentation.content.displayName,
          source: presentation.content.source
        )
      }
      .sheet(
        item: $exportSession,
        onDismiss: exportPresentationDidDismiss
      ) { session in
        ExportProgressView(session: session, coordinator: exports)
      }
      .sheet(isPresented: $isLUTDiagnosticsPresented) {
        if let diagnostics = viewModel.colorPipelineDiagnostics {
          ColorPipelineDiagnosticsSheet(
            diagnostics: diagnostics,
            onUseVideoInput: { colorSpace in
              viewModel.selectedClip?.lutInputColorSpace = colorSpace
              isLUTDiagnosticsPresented = false
            },
            onReviewVideoInput: {
              isLUTDiagnosticsPresented = false
              viewModel.inputConversionMode = .daVinciWideGamutIntermediate
              selectedEffect = .input
            }
          )
        }
      }
      .photosPicker(
        isPresented: $isPhotosPickerPresented,
        selection: $pickerItems,
        selectionBehavior: .ordered,
        matching: .videos,
        photoLibrary: .shared()
      )
      .fileImporter(
        isPresented: $isVideoFileImporterPresented,
        allowedContentTypes: [.movie],
        allowsMultipleSelection: true
      ) { result in
        handleVideoFileImport(result)
      }
      .fileDialogDefaultDirectory(defaultVideoFolderAccess?.url)
      .alert(
        "Something went wrong",
        isPresented: isErrorPresented,
        presenting: errorMessage
      ) { _ in
        Button("OK", role: .cancel) {}
      } message: { message in
        Text(message)
      }
      .onChange(of: isVideoFileImporterPresented) { _, isPresented in
        if isPresented == false {
          defaultVideoFolderAccess = nil
        }
      }
      .onDisappear(perform: viewDidDisappear)
  }

  /// Builds the large layout initializer outside the modifier expression so
  /// Swift can type-check both independently as the editor gains controls.
  private var editorLayout: EditorLayout {
    EditorLayout(
      preview: preview,
      lutPreviewSource: preview.lutPreviewSource,
      clips: viewModel.clips,
      selectedClipID: viewModel.selectedClipID,
      hdrVideoCount: viewModel.hdrVideoCount,
      whiteBalance: viewModel.$whiteBalance,
      exposure: viewModel.$exposure,
      toneCurve: viewModel.$toneCurve,
      colorMixer: viewModel.$colorMixer,
      motionBlur: viewModel.$motionBlur,
      grain: viewModel.$grain,
      selectedEffect: $selectedEffect,
      onOpenLUTLibrary: { isSettingsPresented = true },
      onSelectClip: viewModel.selectClip,
      onRemoveClip: removeClip,
      onSelectPhotos: { isPhotosPickerPresented = true },
      onSelectFiles: presentVideoFileImporter
    )
  }

  // MARK: - Video Collection

  private func viewDidDisappear() {
    videoLoadTask?.cancel()
    defaultVideoFolderAccess = nil
    if exportSession == nil {
      // Navigation may retain this view's state briefly. Release the player
      // item now so its compositor, VideoToolbox session, and IOSurfaces do
      // not depend on SwiftUI's eventual state destruction.
      preview.clear()
    }
  }

  /// Opens Files at the registered video folder when its storage is available.
  private func presentVideoFileImporter() {
    defaultVideoFolderAccess = defaultVideoFolder.makeAccess()
    isVideoFileImporterPresented = true
  }

  private func loadPickedPhotos(_ items: [PhotosPickerItem]) {
    guard items.isEmpty == false else { return }
    loadPickedVideos(photoItems: items, fileURLs: [])
  }

  private func loadPickedVideoFiles(_ fileURLs: [URL]) {
    guard fileURLs.isEmpty == false else { return }
    loadPickedVideos(photoItems: [], fileURLs: fileURLs)
  }

  private func handleVideoFileImport(
    _ result: Result<[URL], any Error>
  ) {
    switch result {
    case .success(let fileURLs):
      loadPickedVideoFiles(fileURLs)
    case .failure(let error):
      if (error as? CocoaError)?.code != .userCancelled {
        errorMessage = error.localizedDescription
      }
    }
  }

  private func loadPickedVideos(
    photoItems: [PhotosPickerItem],
    fileURLs: [URL]
  ) {
    videoLoadTask?.cancel()

    let selectedItems = photoItems
    let selectedFileURLs = fileURLs
    pickerItems = []
    let clips = VideoPickerImport.makeClips(
      photoItems: selectedItems,
      fileURLs: selectedFileURLs
    )
    let clipIDs = Set(clips.map(\.id))
    let requestID = UUID()
    videoLoadRequestID = requestID
    viewModel.append(clips: clips)

    videoLoadTask = Task {
      defer {
        if videoLoadRequestID == requestID {
          let unresolvedIDs = Set(
            clips.filter { $0.isReady == false }.map(\.id)
          )
          viewModel.removeClips(ids: unresolvedIDs)
          videoLoadRequestID = nil
          videoLoadTask = nil
        }
      }

      do {
        let result = try await VideoPickerImport.load(
          clips,
          requiresPhotoLibraryReadAccess: selectedItems.isEmpty == false
        )
        guard
          Task.isCancelled == false,
          videoLoadRequestID == requestID
        else {
          return
        }

        if let failureMessage = result.failureMessage {
          errorMessage = failureMessage
        }
      } catch is CancellationError {
        viewModel.removeClips(ids: clipIDs)
        return
      } catch {
        viewModel.removeClips(ids: clipIDs)
        errorMessage = error.localizedDescription
      }
    }
  }

  private func removeClip(id: VideoClip.ID) {
    viewModel.removeClip(id: id)
    if viewModel.hasVideos == false {
      preview.clear()
      finishEditing()
    }
  }

  /// Releases source-derived analysis before the editor session is discarded.
  private func finishEditing() {
    viewModel.clearStabilizationState()
    onFinishEditing()
  }

  private func showSelectedVideoInformation() {
    guard let clip = viewModel.selectedClip, let content = clip.content else {
      return
    }
    videoInformationPresentation = VideoInformationPresentation(
      id: clip.id,
      content: content
    )
  }

  // MARK: - Preview

  private func reloadPreview() {
    guard let content = viewModel.selectedClip?.content else {
      preview.clear()
      return
    }
    preview.load(content.source)
  }

  private func applyComposition(
    change: VideoPreviewRecipeChange = .complete
  ) {
    if let message = viewModel.applyPreviewRenderPlan(
      viewModel.previewRenderPlan,
      change: change
    ) {
      errorMessage = message
    }
  }

  // MARK: - Export

  private func exportPresentationDidDismiss() {
    Task {
      // Parent-driven sheet removal is rare, but it must still drain media work
      // before rebuilding the editor's preview pipeline.
      await exports.cancelAndDiscardCurrentSession()
      if viewModel.hasVideos {
        preview.resumeRendering()
        applyComposition()
        preview.play()
      }
    }
  }

  private func startExport() {
    guard
      exportSession == nil,
      viewModel.readyClips.isEmpty == false,
      viewModel.isPreparingClips == false,
      viewModel.areReadyClipsPreparedForExport,
      preview.renderState == .ready,
      preview.isLatestRecipeReady
    else {
      return
    }
    do {
      let items: [VideoExportSessionItem] =
        try viewModel.readyClips.enumerated().compactMap {
          index,
          clip -> VideoExportSessionItem? in
          guard let content = clip.content else { return nil }
          return VideoExportSessionItem(
            id: clip.id,
            displayName:
              content.displayName.isEmpty
              ? String(
                localized: "Video \(index + 1)",
                comment:
                  "Fallback export item name. The variable is its position."
              )
              : content.displayName,
            source: content.source,
            colorInfo: content.colorInfo,
            recipe: try viewModel.makeRenderRecipe(
              for: clip,
              requiresReadyStabilization: true
            )
          )
        }
      preview.suspendRendering()
      let session = VideoExportSessionModel(
        items: items
      )
      // Background leases must be registered and submitted as part of this
      // foreground user action, before presenting the progress sheet.
      guard exports.start(session: session) else {
        preview.resumeRendering()
        applyComposition()
        preview.play()
        errorMessage = String(
          localized: "Another export session is still active."
        )
        return
      }
      exportSession = session
    } catch {
      errorMessage = error.localizedDescription
    }
  }
}

/// Isolates toolbar construction from the Editor's presentation and lifecycle
/// modifier chain so each remains a bounded SwiftUI type-checking expression.
private struct EditorToolbarModifier: ViewModifier {

  /// Keep Preview readiness observation inside the toolbar subtree.
  ///
  /// `VideoPreviewModel.latestRecipeState` changes to `.pending` for every
  /// authored render edit. Reading it while `EditorView` builds this modifier
  /// would make the entire editor body depend on Preview's installation state.
  @Environment(EditorViewModel.self) private var viewModel

  let onDiscard: @MainActor @Sendable () -> Void
  let onShowSettings: @MainActor @Sendable () -> Void
  let onShowVideoInformation: @MainActor @Sendable () -> Void
  let onShowLUTDiagnostics: @MainActor @Sendable () -> Void
  let onExport: @MainActor @Sendable () -> Void

  private var canExport: Bool {
    viewModel.hasVideos
      && viewModel.isPreparingClips == false
      && viewModel.areReadyClipsPreparedForExport
      && viewModel.preview.renderState == .ready
      && viewModel.preview.isLatestRecipeReady
  }

  private var canShowVideoInformation: Bool {
    viewModel.selectedClip?.content != nil
  }

  private var showsLUTDiagnostics: Bool {
    viewModel.colorPipelineDiagnostics != nil
  }

  func body(content: Content) -> some View {
    content.toolbar {
      EditorToolbarContent(
        canExport: canExport,
        canShowVideoInformation: canShowVideoInformation,
        showsLUTDiagnostics: showsLUTDiagnostics,
        onDiscard: onDiscard,
        onShowSettings: onShowSettings,
        onShowVideoInformation: onShowVideoInformation,
        onShowLUTDiagnostics: onShowLUTDiagnostics,
        onExport: onExport
      )
    }
  }
}

/// Freezes the selected clip at the moment its Information button is pressed.
private struct VideoInformationPresentation: Identifiable {
  let id: VideoClip.ID
  let content: VideoClip.Content
}

/// Presents ordered source, Base, Look, and delivery boundary disclosures.
private struct ColorPipelineDiagnosticsSheet: View {

  let diagnostics: EditorColorPipelineDiagnostics
  let onUseVideoInput: @MainActor @Sendable (ColorSpaceDescriptor) -> Void
  let onReviewVideoInput: @MainActor @Sendable () -> Void

  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List {
        if let sourceInput = diagnostics.sourceInput {
          Section("Video Input") {
            diagnosticCell(
              title: sourceTitle(sourceInput),
              detail: sourceDetail(sourceInput),
              symbol: "camera.aperture"
            )
            if let recommended = sourceInput.recommendedSourceInput {
              Button("Use \(recommended.name) for Video Input") {
                onUseVideoInput(recommended)
              }
            }
            Button("Review Video Input", action: onReviewVideoInput)
          }
        }

        if diagnostics.pipeline.isEmpty == false {
          Section("Pipeline Order") {
            ForEach(Array(diagnostics.pipeline.enumerated()), id: \.offset) {
              _, diagnostic in
              diagnosticCell(
                title: pipelineTitle(diagnostic),
                detail: pipelineDetail(diagnostic),
                symbol: pipelineSymbol(diagnostic)
              )
            }
          }
        }
      }
      .navigationTitle("Color Pipeline")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
    .presentationDetents([.medium, .large])
    .presentationDragIndicator(.visible)
  }

  private func diagnosticCell(
    title: String,
    detail: String,
    symbol: String
  ) -> some View {
    Label {
      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(.callout.weight(.semibold))
        Text(detail)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    } icon: {
      Image(systemName: symbol)
        .foregroundStyle(.orange)
    }
  }

  private func sourceTitle(_ diagnostic: EditorLUTSourceInputDiagnostic)
    -> String
  {
    switch diagnostic {
    case .inferredSourceIsAsRecorded:
      return "Detected Log source is As Recorded"
    case .selectedSourceDoesNotMatchInference:
      return "Video Input differs from metadata"
    case .unverifiedAsRecorded:
      return "Video Input is unverified"
    }
  }

  private func sourceDetail(_ diagnostic: EditorLUTSourceInputDiagnostic)
    -> String
  {
    switch diagnostic {
    case .inferredSourceIsAsRecorded(
      let inferredSourceInput,
      let pipelineExpectedInput
    ):
      return
        "Metadata identifies \(inferredSourceInput.name). Select it so Farg decodes the source before encoding \(pipelineExpectedInput.name) for the managed grade boundary."
    case .selectedSourceDoesNotMatchInference(
      let selectedSourceInput,
      let inferredSourceInput,
      let pipelineExpectedInput
    ):
      return
        "Metadata identifies \(inferredSourceInput.name), not \(selectedSourceInput.name). The grade separately expects \(pipelineExpectedInput.name)."
    case .unverifiedAsRecorded(let pipelineExpectedInput):
      return
        "As Recorded cannot verify an untagged camera Log before the managed \(pipelineExpectedInput.name) grade boundary."
    }
  }

  private func pipelineTitle(_ diagnostic: ColorGradePipelineDiagnostic)
    -> String
  {
    switch diagnostic {
    case .unmanagedHandoff:
      return "Unmanaged handoff"
    case .managedBridge:
      return "Managed color-space bridge"
    case .managedOutputToDelivery:
      return "Managed output to delivery"
    case .unmanagedOutputToDelivery:
      return "Unmanaged delivery handoff"
    }
  }

  private func pipelineDetail(_ diagnostic: ColorGradePipelineDiagnostic)
    -> String
  {
    switch diagnostic {
    case .unmanagedHandoff(let from, let to):
      return
        "\(from.title) → \(to.title) passes numeric RGB values directly. Farg does not infer the unmanaged color space."
    case .managedBridge(
      let from,
      let to,
      let fromEndpoint,
      let toEndpoint
    ):
      return
        "\(fromEndpoint.title) (\(from.name)) → \(toEndpoint.title) (\(to.name)) decodes to linear Display P3, then encodes the next managed input."
    case .managedOutputToDelivery(let colorSpace, let from):
      return
        "\(from.title) is decoded from \(colorSpace.name) before Farg's SDR Rec.709 delivery transform."
    case .unmanagedOutputToDelivery(let from):
      return
        "\(from.title) writes numeric RGB values directly. Farg adds SDR Rec.709 delivery metadata without inferring or color-matching an output space."
    }
  }

  private func pipelineSymbol(_ diagnostic: ColorGradePipelineDiagnostic)
    -> String
  {
    switch diagnostic {
    case .unmanagedHandoff, .unmanagedOutputToDelivery:
      return "exclamationmark.triangle.fill"
    case .managedBridge:
      return "arrow.triangle.2.circlepath"
    case .managedOutputToDelivery:
      return "display"
    }
  }
}

/// One of the two processing strategies authored inside the Input panel.
enum EditorInputStrategy: Equatable, Sendable {

  /// The analytic CST path with DaVinci Wide Gamut / Intermediate output.
  case daVinciIntermediate

  /// The technical or foundational LUT path that bypasses the Video Input CST.
  case baseLUT

  /// The concise label displayed by the Input panel's segmented selector.
  var title: LocalizedStringResource {
    switch self {
    case .daVinciIntermediate:
      return "DaVinci Intermediate"
    case .baseLUT:
      return "Base LUT"
    }
  }

  /// The pipeline strategy authored by selecting this visible option.
  var inputConversionMode: ColorGradeInputConversionMode {
    switch self {
    case .daVinciIntermediate:
      return .daVinciWideGamutIntermediate
    case .baseLUT:
      return .baseLUT
    }
  }

  /// Resolves the Editor-visible option for a stored pipeline mode.
  ///
  /// `No Conversion` is retained only for App Intent compatibility, so the
  /// Input panel presents the Editor's default CST strategy for that value.
  init(inputConversionMode: ColorGradeInputConversionMode) {
    switch inputConversionMode {
    case .noConversion, .daVinciWideGamutIntermediate:
      self = .daVinciIntermediate
    case .baseLUT:
      self = .baseLUT
    }
  }
}

/// Shows the strategy selector and controls owned by the selected Input path.
private struct EditorInputBindingView: View {

  @Environment(EditorViewModel.self) private var viewModel

  let contentPadding: CGFloat
  let source: LUTPreviewSourceImage?
  let whiteBalance: WhiteBalanceAdjustment
  let exposure: ExposureAdjustment
  let toneCurve: ToneCurveFeature.Curves
  let colorMixer: ColorMixerFeature.Bands

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      EditorInputStrategyPicker(
        strategy: Binding(
          get: {
            EditorInputStrategy(
              inputConversionMode: viewModel.inputConversionMode
            )
          },
          set: { strategy in
            viewModel.inputConversionMode = strategy.inputConversionMode
          }
        ),
        contentPadding: contentPadding
      )

      switch EditorInputStrategy(
        inputConversionMode: viewModel.inputConversionMode
      ) {
      case .daVinciIntermediate:
        EditorLUTInputBindingView(contentPadding: contentPadding)
      case .baseLUT:
        VStack(alignment: .leading, spacing: 8) {
          Text("Base LUT")
            .font(.caption.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
            .padding(.horizontal, contentPadding)

          LUTStripView(
            role: .base,
            inputConversionMode: .baseLUT,
            selectedBaseLUT: nil,
            library: viewModel.library,
            source: source,
            whiteBalance: whiteBalance,
            exposure: exposure,
            toneCurve: toneCurve,
            colorMixer: colorMixer,
            selectedLUTID: viewModel.$selectedBaseLUTID
          )

          Text(
            "The Video Input CST is not applied in this mode. Pre-Look values enter Base LUT without an implicit managed conversion."
          )
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, contentPadding)
        }
      }
    }
    .onAppear {
      // The Editor has no third Input choice. Normalize a compatibility recipe
      // only when its Input panel becomes visible, not from the bottom toolbar.
      switch viewModel.inputConversionMode {
      case .noConversion:
        viewModel.inputConversionMode = .daVinciWideGamutIntermediate
      case .daVinciWideGamutIntermediate, .baseLUT:
        break
      }
    }
  }
}

/// Authors the Input processing strategy without changing toolbar navigation.
private struct EditorInputStrategyPicker: View {

  @Binding var strategy: EditorInputStrategy
  let contentPadding: CGFloat

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Input Method")
        .font(.caption.weight(.semibold))
        .tracking(0.8)
        .foregroundStyle(.secondary)

      Picker("Input Method", selection: $strategy) {
        Text(EditorInputStrategy.daVinciIntermediate.title)
          .tag(EditorInputStrategy.daVinciIntermediate)
        Text(EditorInputStrategy.baseLUT.title)
          .tag(EditorInputStrategy.baseLUT)
      }
      .pickerStyle(.segmented)
      .accessibilityIdentifier("editor-input-strategy-picker")
    }
    .padding(.horizontal, contentPadding)
  }
}

/// Binds the independent Look selector to the active Input strategy.
private struct EditorLookLUTBindingView: View {

  @Environment(EditorViewModel.self) private var viewModel

  let contentPadding: CGFloat
  let source: LUTPreviewSourceImage?
  let whiteBalance: WhiteBalanceAdjustment
  let exposure: ExposureAdjustment
  let toneCurve: ToneCurveFeature.Curves
  let colorMixer: ColorMixerFeature.Bands
  let alwaysShowsList: Bool
  @Binding var navigation: LookSelectorNavigation
  let onOpenLibrary: @MainActor @Sendable () -> Void

  var body: some View {
    LookSelectorView(
      library: viewModel.library,
      previewContext: LookPreviewContext(
        library: viewModel.library,
        source: source,
        inputConversionMode: viewModel.inputConversionMode,
        selectedBaseLUT: viewModel.selectedBaseLUTID.flatMap {
          viewModel.library.lut(id: $0)
        },
        whiteBalance: whiteBalance,
        exposure: exposure,
        toneCurve: toneCurve,
        colorMixer: colorMixer,
        lutInputColorSpace: lutInputColorSpace
      ),
      contentPadding: contentPadding,
      selectedLUTID: viewModel.$selectedLookLUTID,
      alwaysShowsList: alwaysShowsList,
      navigation: $navigation,
      onOpenLibrary: onOpenLibrary
    )
  }

  private var lutInputColorSpace: ColorSpaceDescriptor? {
    switch viewModel.inputConversionMode {
    case .daVinciWideGamutIntermediate:
      return viewModel.selectedClip?.lutInputColorSpaceNode.wrappedValue
    case .noConversion, .baseLUT:
      return nil
    }
  }
}

/// Binds the Video Input control to the currently selected clip's source state.
private struct EditorLUTInputBindingView: View {

  @Environment(EditorViewModel.self) private var viewModel

  let contentPadding: CGFloat

  var body: some View {
    if let clip = viewModel.selectedClip {
      EditorLUTInputControls(
        clip: clip,
        hasActiveColorGrade: (try? viewModel.makeRenderPlan().colorGradePipelinePlan.isActive)
          == true,
        sourceInputDiagnostic:
          viewModel.colorPipelineDiagnostics?.sourceInput
      )
      .padding(.horizontal, contentPadding)
    }
  }
}

/// Authors the selected video's source interpretation and delivery path.
private struct EditorLUTInputControls: View {

  @Bindable var clip: VideoClip
  let hasActiveColorGrade: Bool
  let sourceInputDiagnostic: EditorLUTSourceInputDiagnostic?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 3) {
        Text("Video Input")
          .font(.caption.weight(.semibold))
          .tracking(0.8)
          .foregroundStyle(.secondary)

        Text("This Video")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }

      ColorSpaceSelectionMenu(
        "Video Input",
        selection: $clip.lutInputColorSpace,
        colorSpaces: ColorSpaceDescriptor.lutInputOptions,
        noSelectionTitle: "As Recorded"
      )
      .accessibilityIdentifier("lut-input-color-profile-picker")

      if let sourceInputDiagnostic {
        EditorLUTSourceInputWarning(
          diagnostic: sourceInputDiagnostic,
          onUseRecommendedInput: { colorSpace in
            clip.lutInputColorSpace = colorSpace
          }
        )
      }

      VStack(alignment: .leading, spacing: 4) {
        Text(clip.lutInputColorSpace?.name ?? "As Recorded")
          .font(.callout.weight(.medium))

        Text(
          clip.lutInputColorSpace?.cameraLogSpecification == nil
            ? "No input color transform"
            : hasActiveColorGrade
              ? "Rec.709 output • Color grade active"
              : "Rec.709 output • No color grade"
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }

      if clip.lutInputColorSpace?.cameraLogSpecification != nil {
        Text(
          "Video Input is the CST input. Färg decodes it into the linear working space, applies the pre-Look adjustments, then encodes DaVinci Wide Gamut / Intermediate before Look."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      } else {
        Text(
          "As Recorded leaves source interpretation to its metadata, then prepares DaVinci Wide Gamut / Intermediate before Look."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

/// Explains the selected video's source warning beside the control that fixes it.
private struct EditorLUTSourceInputWarning: View {

  let diagnostic: EditorLUTSourceInputDiagnostic
  let onUseRecommendedInput: @MainActor @Sendable (ColorSpaceDescriptor) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Label {
        warningTitle
      } icon: {
        Image(systemName: "exclamationmark.triangle.fill")
      }
      .font(.caption.weight(.semibold))
      .foregroundStyle(.orange)

      warningMessage
        .font(.caption)
        .foregroundStyle(.secondary)

      if let recommendedSourceInput = diagnostic.recommendedSourceInput {
        Button("Use \(recommendedSourceInput.name)") {
          onUseRecommendedInput(recommendedSourceInput)
        }
        .font(.caption.weight(.semibold))
      }
    }
    .padding(10)
    .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
  }

  @ViewBuilder
  private var warningTitle: some View {
    switch diagnostic {
    case .inferredSourceIsAsRecorded(let inferredSourceInput, _):
      Text("Detected \(inferredSourceInput.name)")
    case .selectedSourceDoesNotMatchInference:
      Text("Video Input Mismatch")
    case .unverifiedAsRecorded:
      Text("Video Input Unverified")
    }
  }

  @ViewBuilder
  private var warningMessage: some View {
    switch diagnostic {
    case .inferredSourceIsAsRecorded(
      let inferredSourceInput,
      let pipelineExpectedInput
    ):
      Text(
        "Video Input is As Recorded. Select \(inferredSourceInput.name) for the recorded pixels; Färg will bridge it to \(pipelineExpectedInput.name) for the managed grade boundary."
      )
    case .selectedSourceDoesNotMatchInference(
      let selectedSourceInput,
      let inferredSourceInput,
      let pipelineExpectedInput
    ):
      Text(
        "Metadata identifies \(inferredSourceInput.name), not \(selectedSourceInput.name). The grade separately expects \(pipelineExpectedInput.name)."
      )
    case .unverifiedAsRecorded(let pipelineExpectedInput):
      Text(
        "The grade expects \(pipelineExpectedInput.name), but As Recorded cannot verify an untagged camera Log. Select the video's exact recording space if it was recorded in Log."
      )
    }
  }
}

/// Places the selected preview above or beside the shared batch inspector.
private struct EditorLayout: View {

  @Environment(EditorViewModel.self) private var viewModel

  @State var hasAppeared: Bool = false
  @State private var effectTabBarHeight: CGFloat = 0
  @State private var lowerPanelHeight: CGFloat = 0
  @State private var filmstripHeight: CGFloat = 0
  @State private var lookNavigation = LookSelectorNavigation()

  let preview: VideoPreviewModel
  let lutPreviewSource: LUTPreviewSourceImage?
  let clips: [VideoClip]
  let selectedClipID: VideoClip.ID?
  let hdrVideoCount: Int
  let whiteBalance: Stored<WhiteBalanceAdjustment>
  let exposure: Stored<ExposureAdjustment>
  let toneCurve: Stored<IdentifiedToneCurves>
  let colorMixer: Stored<ColorMixerFeature.Bands>
  let motionBlur: Stored<MotionBlurSettings>
  let grain: Stored<FilmGrainSettings>
  @Binding var selectedEffect: EditorEffectTab
  let onOpenLUTLibrary: @MainActor @Sendable () -> Void
  let onSelectClip: @MainActor @Sendable (VideoClip.ID) -> Void
  let onRemoveClip: @MainActor @Sendable (VideoClip.ID) -> Void
  let onSelectPhotos: @MainActor @Sendable () -> Void
  let onSelectFiles: @MainActor @Sendable () -> Void

  var body: some View {
    GeometryReader { container in
      let placement = EditorPanelPlacement(size: container.size)
      let showsLookList = lookNavigation.showsList(
        in: selectedEffect,
        placement: placement
      )

      let panelSize = panelSize(
        in: container.size,
        placement: placement,
        showsLookList: showsLookList
      )

      placement.layout {
        VStack(spacing: 0) {
          EditorVideoPlayer(model: preview)
            .frame(
              minWidth: 0,
              maxWidth: .infinity,
              minHeight: 0,
              maxHeight: .infinity,
              alignment: .top
            )
            .padding(4)

          if showsFilmstrip(placement: placement, showsLookList: showsLookList) {
            VideoBatchStripView(
              contentPadding: 12,
              clips: clips,
              selectedClipID: selectedClipID,
              onSelectClip: onSelectClip,
              onRemoveClip: onRemoveClip,
              onSelectPhotos: onSelectPhotos,
              onSelectFiles: onSelectFiles
            )
            .padding(.bottom, filmstripBottomPadding(placement: placement))
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { newHeight in
              filmstripHeight = newHeight
            }
            .transition(.opacity)
          }
        }

        EditorLowerPanel(
          contentHeight: $lowerPanelHeight,
          selectedClipID: selectedClipID,
          lutPreviewSource: lutPreviewSource,
          whiteBalance: whiteBalance,
          exposure: exposure,
          toneCurve: toneCurve,
          colorMixer: colorMixer,
          motionBlur: motionBlur,
          grain: grain,
          selectedEffect: selectedEffect,
          placement: placement,
          lookNavigation: $lookNavigation,
          onOpenLUTLibrary: onOpenLUTLibrary,
          onSelectClip: onSelectClip,
          onRemoveClip: onRemoveClip,
          onSelectPhotos: onSelectPhotos,
          onSelectFiles: onSelectFiles
        )
        .frame(
          height: panelContentHeight(
            maximum: max(panelSize.height - 8, 1),
            placement: placement,
            showsLookList: showsLookList
          ),
          alignment: .top
        )
        .background(
          Rectangle()
            .foregroundStyle(.background.secondary)
        )
        .clipShape(
          ConcentricRectangle()
        )
        .containerShape(.rect(cornerRadius: 30))
        .padding(4)
        .frame(
          width: panelSize.width,
          height: panelSize.height,
          alignment: .bottom
        )
      }
      .animation(.smooth, value: placement)
      .onChange(of: placement) {
        // Folding swaps the row and the list, so this belongs above both.
        lookNavigation.collapse(selectedLUTID: viewModel.selectedLookLUTID)
      }
    }
    .background(
      Rectangle()
        .foregroundStyle(.background)
    )
    .clipShape(
      ConcentricRectangle()
    )
    .containerShape(.rect(cornerRadius: 34))
    .padding(4)
    .safeAreaInset(edge: .bottom) {
      SizingContainer(height: $effectTabBarHeight) {
        EditorEffectTabBar(selection: $selectedEffect)
          .fixedSize(horizontal: false, vertical: true)
          .onGeometryChange(for: CGFloat.self, of: \.size.height) {
            newHeight in
            effectTabBarHeight = newHeight
          }
      }
    }
    .animation(.snappy, value: effectTabBarHeight)
    .animation(.snappy, value: lowerPanelHeight)
    .onAppear {
      hasAppeared = true
    }
    .onChange(of: selectedEffect) {
      // Look always opens at the selected LUT.
      lookNavigation = LookSelectorNavigation()
    }
  }

  /// A list below the video needs the filmstrip's room. Beside it, both fit.
  private func showsFilmstrip(
    placement: EditorPanelPlacement,
    showsLookList: Bool
  ) -> Bool {
    switch placement {
    case .below:
      return showsLookList == false
    case .beside:
      return true
    }
  }

  /// Beside the panel, the filmstrip is what meets the rounded bottom edge.
  private func filmstripBottomPadding(
    placement: EditorPanelPlacement
  ) -> CGFloat {
    switch placement {
    case .below:
      return 0
    case .beside:
      return 12
    }
  }

  /// The space reserved for the panel. The video takes what remains.
  private func panelSize(
    in size: CGSize,
    placement: EditorPanelPlacement,
    showsLookList: Bool
  ) -> CGSize {
    switch placement {
    case .below:
      if showsLookList {
        // Keeps the video in view above the list on every window height.
        return CGSize(width: size.width, height: min(416, size.height * 0.6))
      }
      // The video and the panel share what the filmstrip leaves.
      let available = max(size.height - filmstripHeight, 0)
      return CGSize(
        width: size.width,
        height: max(min(available / 2, available - 128), 0)
      )
    case .beside:
      return CGSize(
        width: min(max(size.width * 0.475, 320), 440),
        height: size.height
      )
    }
  }

  /// Short controls shrink a panel below the video. Beside it, the panel keeps
  /// the full height so it does not jump between tabs.
  private func panelContentHeight(
    maximum: CGFloat,
    placement: EditorPanelPlacement,
    showsLookList: Bool
  ) -> CGFloat {
    switch placement {
    case .below:
      return showsLookList || lowerPanelHeight <= 0
        ? maximum : min(lowerPanelHeight, maximum)
    case .beside:
      return maximum
    }
  }
}

extension LookSelectorNavigation {

  /// Whether the panel shows the scrolling Look list instead of one row.
  fileprivate func showsList(
    in effect: EditorEffectTab,
    placement: EditorPanelPlacement
  ) -> Bool {
    switch effect {
    case .look:
      switch placement {
      case .below:
        return isExpanded
      case .beside:
        return true
      }
    case .input, .whiteBalance, .exposure, .toneCurve, .colorMixer,
      .stabilization, .motionBlur, .grain:
      return false
    }
  }
}

/// Separates the fixed video collection from the scrollable edit controls.
private struct EditorLowerPanel: View {

  /// The natural control height used to shrink short panels and constrain long
  /// panels to a genuinely scrollable viewport.
  @Binding var contentHeight: CGFloat

  let selectedClipID: VideoClip.ID?
  let lutPreviewSource: LUTPreviewSourceImage?
  let whiteBalance: Stored<WhiteBalanceAdjustment>
  let exposure: Stored<ExposureAdjustment>
  let toneCurve: Stored<IdentifiedToneCurves>
  let colorMixer: Stored<ColorMixerFeature.Bands>
  let motionBlur: Stored<MotionBlurSettings>
  let grain: Stored<FilmGrainSettings>
  let selectedEffect: EditorEffectTab
  let placement: EditorPanelPlacement
  @Binding var lookNavigation: LookSelectorNavigation
  let onOpenLUTLibrary: @MainActor @Sendable () -> Void
  let onSelectClip: @MainActor @Sendable (VideoClip.ID) -> Void
  let onRemoveClip: @MainActor @Sendable (VideoClip.ID) -> Void
  let onSelectPhotos: @MainActor @Sendable () -> Void
  let onSelectFiles: @MainActor @Sendable () -> Void

  var body: some View {
    EditorLowerPanelContent(
      contentHeight: $contentHeight,
      contentPadding: 16,
      selectedClipID: selectedClipID,
      lutPreviewSource: lutPreviewSource,
      whiteBalance: whiteBalance,
      exposure: exposure,
      toneCurve: toneCurve,
      colorMixer: colorMixer,
      motionBlur: motionBlur,
      grain: grain,
      selectedEffect: selectedEffect,
      placement: placement,
      lookNavigation: $lookNavigation,
      onOpenLUTLibrary: onOpenLUTLibrary,
      onSelectClip: onSelectClip,
      onRemoveClip: onRemoveClip,
      onSelectPhotos: onSelectPhotos,
      onSelectFiles: onSelectFiles
    )
  }

  /// Composes Videos and EditControl as independent siblings.
  private struct EditorLowerPanelContent: View {

    @Binding var contentHeight: CGFloat

    let contentPadding: CGFloat
    let selectedClipID: VideoClip.ID?
    let lutPreviewSource: LUTPreviewSourceImage?
    let whiteBalance: Stored<WhiteBalanceAdjustment>
    let exposure: Stored<ExposureAdjustment>
    let toneCurve: Stored<IdentifiedToneCurves>
    let colorMixer: Stored<ColorMixerFeature.Bands>
    let motionBlur: Stored<MotionBlurSettings>
    let grain: Stored<FilmGrainSettings>
    let selectedEffect: EditorEffectTab
    let placement: EditorPanelPlacement
    @Binding var lookNavigation: LookSelectorNavigation
    let onOpenLUTLibrary: @MainActor @Sendable () -> Void
    let onSelectClip: @MainActor @Sendable (VideoClip.ID) -> Void
    let onRemoveClip: @MainActor @Sendable (VideoClip.ID) -> Void
    let onSelectPhotos: @MainActor @Sendable () -> Void
    let onSelectFiles: @MainActor @Sendable () -> Void

    var body: some View {
      if lookNavigation.showsList(in: selectedEffect, placement: placement) {
        // The list scrolls on its own below a header that stays in place.
        lookSelector
          .padding(.top, 8)
          .transition(.opacity)
      } else {
        ScrollView {
          EditorControlContent(
            contentPadding: contentPadding,
            selectedEffect: selectedEffect,
            lutPreviewSource: lutPreviewSource,
            whiteBalance: whiteBalance,
            exposure: exposure,
            toneCurve: toneCurve,
            colorMixer: colorMixer,
            motionBlur: motionBlur,
            grain: grain,
            lookSelector: lookSelector
          )
          .padding(.top, topPadding)
          .padding(.bottom, 12)
          .onGeometryChange(for: CGFloat.self, of: \.size.height) { newHeight in
            contentHeight = newHeight
          }
        }
        .scrollBounceBehavior(.basedOnSize)
        .transition(.opacity)
      }
    }

    /// Look's 44-point header row carries part of its own top spacing.
    private var topPadding: CGFloat {
      switch selectedEffect {
      case .look:
        return 8
      case .input, .whiteBalance, .exposure, .toneCurve, .colorMixer,
        .stabilization, .motionBlur, .grain:
        return 12
      }
    }

    private var alwaysShowsLookList: Bool {
      switch placement {
      case .below:
        return false
      case .beside:
        return true
      }
    }

    private var lookSelector: EditorLookLUTBindingView {
      EditorLookLUTBindingView(
        contentPadding: contentPadding,
        source: lutPreviewSource,
        whiteBalance: whiteBalance.wrappedValue,
        exposure: exposure.wrappedValue,
        toneCurve: toneCurve.wrappedValue.curves,
        colorMixer: colorMixer.wrappedValue,
        alwaysShowsList: alwaysShowsLookList,
        navigation: $lookNavigation,
        onOpenLibrary: onOpenLUTLibrary
      )
    }
  }

  /// Orders effect-specific controls and the shared export summary.
  fileprivate struct EditorControlContent: View {

    let contentPadding: CGFloat
    let selectedEffect: EditorEffectTab
    let lutPreviewSource: LUTPreviewSourceImage?
    let whiteBalance: Stored<WhiteBalanceAdjustment>
    let exposure: Stored<ExposureAdjustment>
    let toneCurve: Stored<IdentifiedToneCurves>
    let colorMixer: Stored<ColorMixerFeature.Bands>
    let motionBlur: Stored<MotionBlurSettings>
    let grain: Stored<FilmGrainSettings>
    let lookSelector: EditorLookLUTBindingView

    var body: some View {
      ZStack(alignment: .topLeading) {
        switch selectedEffect {
        case .input:
          EditorInputBindingView(
            contentPadding: contentPadding,
            source: lutPreviewSource,
            whiteBalance: whiteBalance.wrappedValue,
            exposure: exposure.wrappedValue,
            toneCurve: toneCurve.wrappedValue.curves,
            colorMixer: colorMixer.wrappedValue
          )
          .transition(.opacity)

        case .look:
          lookSelector
            .transition(.opacity)

        case .whiteBalance:
          EditorWhiteBalanceControls(whiteBalance: whiteBalance.binding)
            .padding(.horizontal, contentPadding)
            .transition(.opacity)

        case .exposure:
          EditorExposureControls(exposure: exposure.binding)
            .padding(.horizontal, contentPadding)
            .transition(.opacity)

        case .toneCurve:
          FargToneCurveEditor(value: toneCurve.binding)
            .padding(.horizontal, contentPadding)
            .transition(.opacity)

        case .colorMixer:
          ColorMixerControls(adjustment: colorMixer.binding)
            .padding(.horizontal, contentPadding)
            .transition(.opacity)

        case .stabilization:
          EditorStabilizationBindingView()
            .padding(.horizontal, contentPadding)
            .transition(.opacity)

        case .motionBlur:
          EditorMotionBlurControls(settings: motionBlur.binding)
            .padding(.horizontal, contentPadding)
            .transition(.opacity)

        case .grain:
          EditorGrainControls(settings: grain.binding)
            .padding(.horizontal, contentPadding)
            .transition(.opacity)
        }
      }
      .animation(.smooth, value: selectedEffect)
    }
  }

  /// Authors relative Temperature and Tint before Exposure, Curve, and grade.
  ///
  /// One Grid shares title and Slider column widths across both axes.
  /// Current values stay centered between the endpoint labels below each track.
  fileprivate struct EditorWhiteBalanceControls: View {

    @Binding var whiteBalance: WhiteBalanceAdjustment

    var body: some View {
      VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .center, spacing: 12) {
          VStack(alignment: .leading, spacing: 3) {
            Text("White Balance")
              .font(.caption.weight(.semibold))
              .tracking(0.8)
              .foregroundStyle(.secondary)

            Text("Before LUT")
              .font(.caption2)
              .foregroundStyle(.secondary)
          }

          Spacer(minLength: 12)

          Button("Reset") {
            whiteBalance = .neutral
          }
          .font(.caption)
          .disabled(whiteBalance.isNeutral)
          .accessibilityIdentifier("white-balance-reset")
        }

        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
          GridRow(alignment: .center) {
            Text("Temperature")
              .font(.caption)
              .foregroundStyle(.secondary)
              .gridColumnAlignment(.leading)

            ColorAdjustmentSlider(
              value: $whiteBalance.temperature,
              range: WhiteBalanceAdjustment.supportedTemperatureRange,
              step: WhiteBalanceAdjustment.temperatureStep,
              neutralValue: 0,
              gradient: ColorAdjustmentSliderGradients.temperature
            )
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Temperature")
            .accessibilityValue(
              Text(
                "\(whiteBalance.temperature, format: .number.sign(strategy: .always(includingZero: false)).precision(.fractionLength(0))) K"
              )
            )
            .accessibilityIdentifier("white-balance-temperature-slider")
          }

          GridRow {
            Color.clear
              .frame(width: 0, height: 0)

            HStack(spacing: 0) {
              Text("Cool")
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(.tertiary)

              HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(
                  whiteBalance.temperature,
                  format: .number
                    .sign(strategy: .always(includingZero: false))
                    .precision(.fractionLength(0))
                )
                Text("K")
              }
              .font(.caption)
              .monospacedDigit()
              .foregroundStyle(.primary)
              .frame(maxWidth: .infinity)

              Text("Warm")
                .frame(maxWidth: .infinity, alignment: .trailing)
                .foregroundStyle(.tertiary)
            }
            .font(.caption2)
          }

          GridRow(alignment: .center) {
            Text("Tint")
              .font(.caption)
              .foregroundStyle(.secondary)

            ColorAdjustmentSlider(
              value: $whiteBalance.tint,
              range: WhiteBalanceAdjustment.supportedTintRange,
              step: WhiteBalanceAdjustment.tintStep,
              neutralValue: 0,
              gradient: ColorAdjustmentSliderGradients.tint
            )
            .frame(maxWidth: .infinity)
            .accessibilityLabel("Tint")
            .accessibilityValue(
              Text(
                whiteBalance.tint,
                format: .number
                  .sign(strategy: .always(includingZero: false))
                  .precision(.fractionLength(0))
              )
            )
            .accessibilityIdentifier("white-balance-tint-slider")
          }

          GridRow {
            Color.clear
              .frame(width: 0, height: 0)

            HStack(spacing: 0) {
              Text("Green")
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(.tertiary)

              Text(
                whiteBalance.tint,
                format: .number
                  .sign(strategy: .always(includingZero: false))
                  .precision(.fractionLength(0))
              )
              .font(.caption)
              .monospacedDigit()
              .foregroundStyle(.primary)
              .frame(maxWidth: .infinity)

              Text("Magenta")
                .frame(maxWidth: .infinity, alignment: .trailing)
                .foregroundStyle(.tertiary)
            }
            .font(.caption2)
          }
        }

        Text(
          "Corrects the source white point before Exposure and the color grade."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }
    }
  }

  /// Authors a photographic exposure offset before Curve and the fixed grade.
  fileprivate struct EditorExposureControls: View {

    @Binding var exposure: ExposureAdjustment

    var body: some View {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .center, spacing: 12) {
          VStack(alignment: .leading, spacing: 3) {
            Text("Exposure")
              .font(.caption.weight(.semibold))
              .tracking(0.8)
              .foregroundStyle(.secondary)

            Text("Before LUT")
              .font(.caption2)
              .foregroundStyle(.secondary)
          }

          Spacer(minLength: 12)

          Button("Reset") {
            exposure = .neutral
          }
          .font(.caption)
          .disabled(exposure.isNeutral)
          .accessibilityIdentifier("exposure-reset")
        }

        HStack(alignment: .firstTextBaseline, spacing: 12) {
          Text("Exposure")
            .font(.caption)
            .foregroundStyle(.secondary)

          Spacer(minLength: 12)

          HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(
              exposure.ev,
              format: .number.precision(.fractionLength(1))
            )
            Text("EV")
          }
          .font(.caption)
          .monospacedDigit()
          .foregroundStyle(.primary)
        }

        ColorAdjustmentSlider(
          value: $exposure.ev,
          range: ExposureAdjustment.supportedEVRange,
          step: ExposureAdjustment.evStep,
          neutralValue: 0,
          gradient: ColorAdjustmentSliderGradients.exposure
        )
        .accessibilityLabel("Exposure")
        .accessibilityValue(
          Text(
            "\(exposure.ev, format: .number.precision(.fractionLength(1))) EV"
          )
        )
        .accessibilityIdentifier("exposure-slider")

        Text(
          "Adjusts light before the selected Input strategy and Look change the image's color response."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }
    }
  }

  /// Exposes Apple's Optical Flow motion blur without presenting backend tuning
  /// as a physical shutter angle.
  fileprivate struct EditorMotionBlurControls: View {

    @Binding var settings: MotionBlurSettings
    var isSupported = MotionBlurAvailability.isSupported

    private var strength: Binding<Double> {
      Binding(
        get: { Double(settings.strength) },
        set: { settings.strength = Int($0.rounded()) }
      )
    }

    private var strengthRange: ClosedRange<Double> {
      Double(
        MotionBlurSettings.strengthRange.lowerBound
      )...Double(MotionBlurSettings.strengthRange.upperBound)
    }

    var body: some View {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .center, spacing: 12) {
          VStack(alignment: .leading, spacing: 3) {
            Text("Motion Blur")
              .font(.caption.weight(.semibold))
              .tracking(0.8)
              .foregroundStyle(.secondary)

            Text("Optical Flow")
              .font(.caption2)
              .foregroundStyle(.secondary)
          }

          Spacer(minLength: 12)

          Toggle("Motion Blur", isOn: $settings.isEnabled)
            .labelsHidden()
            .tint(.primary)
            .disabled(isSupported == false)
            .accessibilityIdentifier("motion-blur-toggle")
        }

        if isSupported == false {
          Text(
            "Requires a supported iPhone. Optical Flow isn't available in Simulator."
          )
          .font(.caption)
          .foregroundStyle(.secondary)
        } else if settings.isEnabled {
          HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Strength")
              .font(.caption)
              .foregroundStyle(.secondary)

            Spacer(minLength: 12)

            Text(settings.strength, format: .number)
              .font(.caption)
              .monospacedDigit()
              .foregroundStyle(.primary)
          }

          ThumblessSlider(value: strength, range: strengthRange, step: 1)
            .tint(.primary)
            .accessibilityLabel("Motion blur strength")
            .accessibilityValue(settings.strength.formatted())
        } else {
          Text("Uses adjacent frames to create ND-like motion trails.")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      .animation(.snappy, value: settings.isEnabled)
    }
  }

  /// Exposes the Core Image film-grain overlay applied after the selected
  /// LUT. Grain has no device-support requirement, so unlike Motion Blur it
  /// presents no availability state.
  fileprivate struct EditorGrainControls: View {

    @Binding var settings: FilmGrainSettings

    private var intensity: Binding<Double> {
      Binding(
        get: { Double(settings.intensity) },
        set: { settings.intensity = Int($0.rounded()) }
      )
    }

    private var size: Binding<Double> {
      Binding(
        get: { Double(settings.size) },
        set: { settings.size = Int($0.rounded()) }
      )
    }

    private var valueRange: ClosedRange<Double> {
      Double(
        FilmGrainSettings.valueRange.lowerBound
      )...Double(FilmGrainSettings.valueRange.upperBound)
    }

    var body: some View {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .center, spacing: 12) {
          VStack(alignment: .leading, spacing: 3) {
            Text("Grain")
              .font(.caption.weight(.semibold))
              .tracking(0.8)
              .foregroundStyle(.secondary)

            Text("Film Grain")
              .font(.caption2)
              .foregroundStyle(.secondary)
          }

          Spacer(minLength: 12)

          Toggle("Grain", isOn: $settings.isEnabled)
            .labelsHidden()
            .tint(.primary)
            .accessibilityIdentifier("grain-toggle")
        }

        if settings.isEnabled {
          HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Intensity")
              .font(.caption)
              .foregroundStyle(.secondary)

            Spacer(minLength: 12)

            Text(settings.intensity, format: .number)
              .font(.caption)
              .monospacedDigit()
              .foregroundStyle(.primary)
          }

          ThumblessSlider(value: intensity, range: valueRange, step: 1)
            .tint(.primary)
            .accessibilityLabel("Grain intensity")
            .accessibilityValue(settings.intensity.formatted())

          HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Size")
              .font(.caption)
              .foregroundStyle(.secondary)

            Spacer(minLength: 12)

            Text(settings.size, format: .number)
              .font(.caption)
              .monospacedDigit()
              .foregroundStyle(.primary)
          }

          ThumblessSlider(value: size, range: valueRange, step: 1)
            .tint(.primary)
            .accessibilityLabel("Grain size")
            .accessibilityValue(settings.size.formatted())
        } else {
          Text("Adds film-like grain texture over the graded image.")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      .animation(.snappy, value: settings.isEnabled)
    }
  }

}

extension ShapeStyle where Self == Color {
  static var debug: Self {
    #if DEBUG
      return Color.red
    #else
      return Color.clear
    #endif
  }
}
/// Keeps editor navigation, source information, and the primary Export action reachable.
private struct EditorToolbarContent: ToolbarContent {

  let canExport: Bool
  let canShowVideoInformation: Bool
  let showsLUTDiagnostics: Bool
  /// Finishes the editor after the user selects the destructive discard action.
  let onDiscard: @MainActor @Sendable () -> Void
  let onShowSettings: @MainActor @Sendable () -> Void
  let onShowVideoInformation: @MainActor @Sendable () -> Void
  let onShowLUTDiagnostics: @MainActor @Sendable () -> Void
  let onExport: @MainActor @Sendable () -> Void

  var body: some ToolbarContent {
    ToolbarItem(placement: .topBarLeading) {
      Menu {
        Button("Discard Edits", role: .destructive, action: onDiscard)
      } label: {
        Image(systemName: "xmark")
      }
      .accessibilityLabel("Close Editor")
      .accessibilityIdentifier("discard-editor-edits")
    }

    ToolbarSpacer(.fixed, placement: .topBarLeading)

    ToolbarItem(placement: .topBarLeading) {
      Button(action: onShowSettings) {
        Image(systemName: "gearshape")
      }
      .accessibilityLabel("Settings")
    }

    ToolbarItem(placement: .topBarTrailing) {
      Button(action: onShowVideoInformation) {
        Image(systemName: "info")
      }
      .disabled(canShowVideoInformation == false)
      .accessibilityLabel("Video Information")
      .accessibilityIdentifier("show-video-information")
    }

    if showsLUTDiagnostics {
      ToolbarItem(placement: .topBarTrailing) {
        Button(action: onShowLUTDiagnostics) {
          Image(systemName: "exclamationmark.triangle.fill")
        }
        .tint(.orange)
        .accessibilityLabel("LUT Diagnostics")
        .accessibilityIdentifier("show-lut-diagnostics")
      }
    }

    ToolbarSpacer(.fixed, placement: .topBarTrailing)

    ToolbarItem(placement: .topBarTrailing) {
      Button(
        action: onExport,
        label: {
          Image(systemName: "square.and.arrow.up")
        }
      )
      .disabled(canExport == false)
      .accessibilityIdentifier("export-videos")
    }
  }
}

#Preview("Editor") {
  let model = EditorViewModel(
    library: LUTLibrary(),
    defaultVideoFolder: DefaultVideoFolderStore(),
    previewSamples: LUTPreviewSampleLibrary(),
    initialClips: []
  )

  NavigationStack {
    EditorView(
      exports: BackgroundExportCoordinator(directory: .temporaryDirectory.appending(path: UUID().uuidString)),
      onFinishEditing: {}
    )
    .environment(model)
    .navigationBarTitleDisplayMode(.inline)
  }
}
