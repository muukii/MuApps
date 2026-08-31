//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import FargMotionBlur
import Foundation
import MuComponents
import Photos
import PhotosUI
import StateGraph
import SwiftUI
import ToneCurveUI
import UniformTypeIdentifiers

/// Authors one shared LUT recipe over an ordered collection of videos.
struct EditorView: View {

  @Environment(EditorViewModel.self) private var viewModel
  let onFinishEditing: @MainActor @Sendable () -> Void

  @State private var pickerItems: [PhotosPickerItem] = []
  @State private var isPhotosPickerPresented = false
  @State private var isVideoFileImporterPresented = false
  @State private var defaultVideoFolderAccess: DefaultVideoFolderAccess?
  @State private var isSettingsPresented = false
  @State private var videoInformationPresentation: VideoInformationPresentation?
  @State private var selectedEffect: EditorEffectTab = .lut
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

  private var lutDiagnostic: LUTDiagnosticPresentation? {
    guard
      let selectedLUTID = viewModel.selectedLUTID,
      let lut = library.lut(id: selectedLUTID),
      let diagnostics = viewModel.selectedLUTDiagnostics
    else {
      return nil
    }
    return LUTDiagnosticPresentation(
      lutName: lut.name,
      diagnostics: diagnostics
    )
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
          canExport:
            viewModel.hasVideos
            && viewModel.isPreparingClips == false
            && viewModel.areReadyClipsPreparedForExport
            && preview.renderState == .ready
            && preview.isLatestRecipeReady,
          canShowVideoInformation: viewModel.selectedClip?.content != nil,
          showsLUTDiagnostics: lutDiagnostic != nil,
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
      .onChange(of: viewModel.selectedClip?.content?.source.id) { _, _ in
        reloadPreview()
      }
      .onChange(of: viewModel.selectedClip?.lutInputColorSpace) { _, _ in
        applyComposition()
        updateLUTPreviewContext()
      }
      .onChange(of: viewModel.selectedLUTID) { _, _ in
        viewModel.reconcileSelectedLUT()
        applyComposition()
      }
      .onChange(of: viewModel.amount) { _, _ in applyComposition() }
  }

  private var adjustmentObservedEditor: some View {
    mediaObservedEditor
      .onChange(of: viewModel.whiteBalance) { _, _ in
        applyComposition(change: .parametricDocument)
        updateLUTPreviewContext()
      }
      .onChange(of: viewModel.exposure) { _, _ in
        applyComposition(change: .parametricDocument)
        updateLUTPreviewContext()
      }
      .onChange(of: viewModel.toneCurve) { previousValue, value in
        guard
          ToneCurveRenderIdentity(activeValue: previousValue)
            != ToneCurveRenderIdentity(activeValue: value)
        else {
          return
        }
        applyComposition(change: .parametricDocument)
        updateLUTPreviewContext()
      }
      .onChange(of: viewModel.motionBlur) { _, _ in
        applyComposition(change: .motionBlur)
      }
      .onChange(
        of: viewModel.selectedClip?.stabilization.renderRevision
      ) { _, _ in
        applyComposition()
      }
      .onChange(of: viewModel.grain) { _, _ in
        applyComposition(change: .parametricDocument)
      }
      .onChange(of: preview.renderingErrorMessage) { _, message in
        if let message {
          errorMessage = message
        }
      }
  }

  private var previewObservedEditor: some View {
    adjustmentObservedEditor
      .onChange(of: preview.lutPreviewSource?.id, initial: true) { _, _ in
        updateLUTPreviewContext()
      }
      .onChange(of: library.revision, initial: true) { _, _ in
        lutPreviewModels.synchronize(lutIDs: library.luts.map(\.id))
        updateLUTPreviewContext()
      }
      .onChange(of: library.revision) { _, _ in
        viewModel.reconcileSelectedLUT()
        // A synchronized LUT may keep the same ID while its fingerprint changes.
        applyComposition()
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
        ExportProgressView(session: session)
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
        "LUT Diagnostics",
        isPresented: $isLUTDiagnosticsPresented,
        presenting: lutDiagnostic
      ) { diagnostic in
        if let recommendedSourceInput =
          diagnostic.diagnostics.sourceInput?.recommendedSourceInput
        {
          Button("Use \(recommendedSourceInput.name) for Video Input") {
            viewModel.selectedClip?.lutInputColorSpace = recommendedSourceInput
          }
        }
        if diagnostic.diagnostics.sourceInput != nil {
          Button("Review Video Input") {
            selectedEffect = .lutInput
          }
        }
        Button("OK", role: .cancel) {}
      } message: { diagnostic in
        Text(diagnostic.message)
      }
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
      motionBlur: viewModel.$motionBlur,
      grain: viewModel.$grain,
      selectedEffect: $selectedEffect,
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
    applyComposition()
  }

  private func applyComposition(
    change: VideoPreviewRecipeChange = .complete
  ) {
    guard let content = viewModel.selectedClip?.content else { return }
    do {
      let recipe = try viewModel.makeRenderRecipe()
      preview.apply(
        recipe: recipe,
        for: content.source,
        colorInfo: content.colorInfo,
        change: change
      )
    } catch {
      preview.failCurrentRender(error)
      errorMessage = error.localizedDescription
    }
  }

  /// Invalidates LUT stills when their source, bytes, profile, or input changes.
  private func updateLUTPreviewContext() {
    lutPreviewModels.updateContext(
      LUTPreviewContextID(
        sourceID: preview.lutPreviewSource?.id,
        libraryRevision: library.revision,
        exposureEV: viewModel.exposure.ev,
        whiteBalanceTemperature: viewModel.whiteBalance.temperature,
        whiteBalanceTint: viewModel.whiteBalance.tint,
        toneCurveIdentity: ToneCurveRenderIdentity(
          activeValue: viewModel.toneCurve
        ),
        lutInputColorSpace: viewModel.selectedClip?.lutInputColorSpace
      )
    )
  }

  // MARK: - Export

  private func exportPresentationDidDismiss() {
    Task {
      // Parent-driven sheet removal is rare, but it must still drain media work
      // before rebuilding the editor's preview pipeline.
      await BackgroundExportCoordinator.shared
        .cancelAndDiscardCurrentSession()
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
      guard BackgroundExportCoordinator.shared.start(session: session) else {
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

  let canExport: Bool
  let canShowVideoInformation: Bool
  let showsLUTDiagnostics: Bool
  let onDiscard: @MainActor @Sendable () -> Void
  let onShowSettings: @MainActor @Sendable () -> Void
  let onShowVideoInformation: @MainActor @Sendable () -> Void
  let onShowLUTDiagnostics: @MainActor @Sendable () -> Void
  let onExport: @MainActor @Sendable () -> Void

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

/// Freezes the selected LUT's warning copy when its toolbar button is pressed.
private struct LUTDiagnosticPresentation {

  let lutName: String
  let diagnostics: EditorLUTDiagnostics

  /// Localized diagnostic paragraphs shown by the native alert.
  var message: String {
    [sourceInputMessage, lutContractMessage]
      .compactMap { $0 }
      .joined(separator: "\n\n")
  }

  private var sourceInputMessage: String? {
    guard let sourceInput = diagnostics.sourceInput else { return nil }
    switch sourceInput {
    case .inferredSourceIsAsRecorded(
      let inferredSourceInput,
      let lutExpectedInput
    ):
      return String(
        localized:
          "Video metadata identifies \(inferredSourceInput.name), but Video Input is As Recorded. Select \(inferredSourceInput.name) so Färg decodes the recorded pixels before encoding \(lutExpectedInput.name) for \(lutName). The video and LUT inputs do not have to match."
      )
    case .selectedSourceDoesNotMatchInference(
      let selectedSourceInput,
      let inferredSourceInput,
      let lutExpectedInput
    ):
      return String(
        localized:
          "Video metadata identifies \(inferredSourceInput.name), but Video Input is \(selectedSourceInput.name). Select \(inferredSourceInput.name) for the recorded pixels. \(lutName) expects \(lutExpectedInput.name); Färg bridges the source through linear light, so the video and LUT inputs do not have to match."
      )
    case .unverifiedAsRecorded(let lutExpectedInput):
      return String(
        localized:
          "\(lutName) expects \(lutExpectedInput.name), but Video Input is As Recorded. Färg cannot verify or decode an untagged camera Log in this state. If this video was recorded in Log, select its exact recording space under Input; Färg will bridge it through linear light to the LUT's expected input."
      )
    }
  }

  private var lutContractMessage: String? {
    guard let lutContract = diagnostics.lutContract else { return nil }
    switch lutContract {
    case .unknown:
      return String(
        localized:
          "\(lutName) has an Unknown Input or Output. With As Recorded, Färg applies the LUT directly. With a camera Log Input, it uses the legacy DaVinci Intermediate compatibility path. Preview and Export remain available, but the result may differ from the LUT author's intent. Set both values in Settings for color-managed rendering."
      )
    case .finalRec709Transform(let outputColorSpace):
      return String(
        localized:
          "\(lutName) declares \(outputColorSpace.name) output. Färg decodes that space and converts it to Rec.709 for Preview and Export. This technical conversion adds no manufacturer display look or tone mapping."
      )
    }
  }
}

/// Binds the LUT control to session graph state at the edge of the display tree.
private struct EditorLUTStripBindingView: View {

  @Environment(EditorViewModel.self) private var viewModel

  let source: LUTPreviewSourceImage?
  let whiteBalance: WhiteBalanceAdjustment
  let exposure: ExposureAdjustment
  let toneCurve: ToneCurveEditorValue
  let onReviewVideoInput: @MainActor @Sendable () -> Void

  var body: some View {
    LUTStripView(
      library: viewModel.library,
      source: source,
      whiteBalance: whiteBalance,
      exposure: exposure,
      toneCurve: toneCurve,
      videoInputNode: viewModel.selectedClip?.lutInputColorSpaceNode,
      inferredSourceColorSpace:
        viewModel.selectedClip?.content?.inferredSourceColorSpace,
      _selectedLUTID: viewModel.$selectedLUTID,
      onReviewVideoInput: onReviewVideoInput
    )
  }
}

/// Binds the LUT-input control to the currently selected clip's source state.
private struct EditorLUTInputBindingView: View {

  @Environment(EditorViewModel.self) private var viewModel

  let contentPadding: CGFloat

  var body: some View {
    if let clip = viewModel.selectedClip {
      EditorLUTInputControls(
        clip: clip,
        hasSelectedLUT: viewModel.selectedLUTID != nil,
        sourceInputDiagnostic:
          viewModel.selectedLUTDiagnostics?.sourceInput
      )
      .padding(.horizontal, contentPadding)
    }
  }
}

/// Authors the selected video's source interpretation for LUT evaluation.
private struct EditorLUTInputControls: View {

  @Bindable var clip: VideoClip
  let hasSelectedLUT: Bool
  let sourceInputDiagnostic: EditorLUTSourceInputDiagnostic?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 3) {
        Text("LUT Input")
          .font(.caption.weight(.semibold))
          .tracking(0.8)
          .foregroundStyle(.secondary)

        Text("This Video")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }

      ColorSpaceSelectionMenu(
        "LUT Input",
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
            : "DaVinci Wide Gamut / Intermediate before LUT"
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }

      if clip.lutInputColorSpace?.cameraLogSpecification != nil {
        Text(
          "Log footage is converted to DaVinci Wide Gamut / Intermediate before the LUT. Every LUT remains available; choose one designed for that input when color accuracy matters."
        )
        .font(.caption)
        .foregroundStyle(.secondary)

        if hasSelectedLUT == false {
          Text("The input transform becomes active when you select a LUT.")
            .font(.caption)
            .foregroundStyle(.tertiary)
        }
      } else {
        Text(
          "Uses the source color metadata and preserves Färg's existing render path."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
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
      let lutExpectedInput
    ):
      Text(
        "Video Input is As Recorded. Select \(inferredSourceInput.name) for the recorded pixels; Färg will bridge it to \(lutExpectedInput.name) for the LUT."
      )
    case .selectedSourceDoesNotMatchInference(
      let selectedSourceInput,
      let inferredSourceInput,
      let lutExpectedInput
    ):
      Text(
        "Metadata identifies \(inferredSourceInput.name), not \(selectedSourceInput.name). The LUT separately expects \(lutExpectedInput.name)."
      )
    case .unverifiedAsRecorded(let lutExpectedInput):
      Text(
        "This LUT expects \(lutExpectedInput.name), but As Recorded cannot verify an untagged camera Log. Select the video's exact recording space if it was recorded in Log."
      )
    }
  }
}

/// Places the selected preview above or beside the shared batch inspector.
private struct EditorLayout: View {

  @State var hasAppeared: Bool = false
  @State private var effectTabBarHeight: CGFloat = 0
  @State private var lowerPanelHeight: CGFloat = 0

  let preview: VideoPreviewModel
  let lutPreviewSource: LUTPreviewSourceImage?
  let clips: [VideoClip]
  let selectedClipID: VideoClip.ID?
  let hdrVideoCount: Int
  let whiteBalance: Stored<WhiteBalanceAdjustment>
  let exposure: Stored<ExposureAdjustment>
  let toneCurve: Stored<ToneCurveEditorValue>
  let motionBlur: Stored<MotionBlurSettings>
  let grain: Stored<FilmGrainFeature>
  @Binding var selectedEffect: EditorEffectTab
  let onSelectClip: @MainActor @Sendable (VideoClip.ID) -> Void
  let onRemoveClip: @MainActor @Sendable (VideoClip.ID) -> Void
  let onSelectPhotos: @MainActor @Sendable () -> Void
  let onSelectFiles: @MainActor @Sendable () -> Void

  var body: some View {
    VStack(spacing: 0) {

      EditorVideoPlayer(model: preview)
        .frame(
          minWidth: 0,
          maxWidth: .infinity,
          minHeight: 120,
          maxHeight: .infinity,
          alignment: .top
        )
        .padding(4)
      //        .aspectRatio(.init(width: 4, height: 5), contentMode: .fit)
      //        .fixedSize(horizontal: false, vertical: true)

      VideoBatchStripView(
        contentPadding: 12,
        clips: clips,
        selectedClipID: selectedClipID,
        onSelectClip: onSelectClip,
        onRemoveClip: onRemoveClip,
        onSelectPhotos: onSelectPhotos,
        onSelectFiles: onSelectFiles
      )

      GeometryReader { proxy in
        SizingContainer(height: $lowerPanelHeight) {
          EditorLowerPanel(
            selectedClipID: selectedClipID,
            lutPreviewSource: lutPreviewSource,
            whiteBalance: whiteBalance,
            exposure: exposure,
            toneCurve: toneCurve,
            motionBlur: motionBlur,
            grain: grain,
            selectedEffect: selectedEffect,
            onReviewVideoInput: {
              selectedEffect = .lutInput
            },
            onSelectClip: onSelectClip,
            onRemoveClip: onRemoveClip,
            onSelectPhotos: onSelectPhotos,
            onSelectFiles: onSelectFiles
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
          .frame(maxHeight: proxy.size.height)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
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
  }
}

/// Separates the fixed video collection from the scrollable edit controls.
private struct EditorLowerPanel: View {

  let selectedClipID: VideoClip.ID?
  let lutPreviewSource: LUTPreviewSourceImage?
  let whiteBalance: Stored<WhiteBalanceAdjustment>
  let exposure: Stored<ExposureAdjustment>
  let toneCurve: Stored<ToneCurveEditorValue>
  let motionBlur: Stored<MotionBlurSettings>
  let grain: Stored<FilmGrainFeature>
  let selectedEffect: EditorEffectTab
  let onReviewVideoInput: @MainActor @Sendable () -> Void
  let onSelectClip: @MainActor @Sendable (VideoClip.ID) -> Void
  let onRemoveClip: @MainActor @Sendable (VideoClip.ID) -> Void
  let onSelectPhotos: @MainActor @Sendable () -> Void
  let onSelectFiles: @MainActor @Sendable () -> Void

  var body: some View {
    EditorLowerPanelContent(
      contentPadding: 16,
      selectedClipID: selectedClipID,
      lutPreviewSource: lutPreviewSource,
      whiteBalance: whiteBalance,
      exposure: exposure,
      toneCurve: toneCurve,
      motionBlur: motionBlur,
      grain: grain,
      selectedEffect: selectedEffect,
      onReviewVideoInput: onReviewVideoInput,
      onSelectClip: onSelectClip,
      onRemoveClip: onRemoveClip,
      onSelectPhotos: onSelectPhotos,
      onSelectFiles: onSelectFiles
    )
  }

  /// Composes Videos and EditControl as independent siblings.
  private struct EditorLowerPanelContent: View {

    let contentPadding: CGFloat
    let selectedClipID: VideoClip.ID?
    let lutPreviewSource: LUTPreviewSourceImage?
    let whiteBalance: Stored<WhiteBalanceAdjustment>
    let exposure: Stored<ExposureAdjustment>
    let toneCurve: Stored<ToneCurveEditorValue>
    let motionBlur: Stored<MotionBlurSettings>
    let grain: Stored<FilmGrainFeature>
    let selectedEffect: EditorEffectTab
    let onReviewVideoInput: @MainActor @Sendable () -> Void
    let onSelectClip: @MainActor @Sendable (VideoClip.ID) -> Void
    let onRemoveClip: @MainActor @Sendable (VideoClip.ID) -> Void
    let onSelectPhotos: @MainActor @Sendable () -> Void
    let onSelectFiles: @MainActor @Sendable () -> Void

    var body: some View {
      ScrollView {
        EditorControlContent(
          contentPadding: contentPadding,
          selectedEffect: selectedEffect,
          lutPreviewSource: lutPreviewSource,
          whiteBalance: whiteBalance,
          exposure: exposure,
          toneCurve: toneCurve,
          motionBlur: motionBlur,
          grain: grain,
          onReviewVideoInput: onReviewVideoInput
        )
        .padding(.vertical, 12)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
  }

  /// Orders effect-specific controls and the shared export summary.
  fileprivate struct EditorControlContent: View {

    let contentPadding: CGFloat
    let selectedEffect: EditorEffectTab
    let lutPreviewSource: LUTPreviewSourceImage?
    let whiteBalance: Stored<WhiteBalanceAdjustment>
    let exposure: Stored<ExposureAdjustment>
    let toneCurve: Stored<ToneCurveEditorValue>
    let motionBlur: Stored<MotionBlurSettings>
    let grain: Stored<FilmGrainFeature>
    let onReviewVideoInput: @MainActor @Sendable () -> Void

    var body: some View {
      ZStack(alignment: .topLeading) {
        switch selectedEffect {
        case .lutInput:
          EditorLUTInputBindingView(contentPadding: contentPadding)
            .transition(.opacity)

        case .lut:
          EditorLUTStripBindingView(
            source: lutPreviewSource,
            whiteBalance: whiteBalance.wrappedValue,
            exposure: exposure.wrappedValue,
            toneCurve: toneCurve.wrappedValue,
            onReviewVideoInput: onReviewVideoInput
          )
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
          ToneCurveEditor(value: toneCurve.binding)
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

  /// Authors relative Temperature and Tint before Exposure, Curve, and LUT.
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

            ThumblessSlider(
              value: $whiteBalance.temperature,
              range: WhiteBalanceAdjustment.supportedTemperatureRange,
              step: WhiteBalanceAdjustment.temperatureStep
            )
            .frame(maxWidth: .infinity)
            .tint(.primary)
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

            ThumblessSlider(
              value: $whiteBalance.tint,
              range: WhiteBalanceAdjustment.supportedTintRange,
              step: WhiteBalanceAdjustment.tintStep
            )
            .frame(maxWidth: .infinity)
            .tint(.primary)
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
          "Corrects the source white point before Exposure and the LUT."
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }
    }
  }

  /// Authors a photographic exposure offset before Curve and the selected LUT.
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

        ThumblessSlider(
          value: $exposure.ev,
          range: ExposureAdjustment.supportedEVRange,
          step: ExposureAdjustment.evStep
        )
        .tint(.primary)
        .accessibilityLabel("Exposure")
        .accessibilityValue(
          Text(
            "\(exposure.ev, format: .number.precision(.fractionLength(1))) EV"
          )
        )
        .accessibilityIdentifier("exposure-slider")

        Text(
          "Adjusts light before the LUT changes the image's color response."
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

    @Binding var settings: FilmGrainFeature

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
        FilmGrainFeature.valueRange.lowerBound
      )...Double(FilmGrainFeature.valueRange.upperBound)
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
      onFinishEditing: {}
    )
    .environment(model)
    .navigationBarTitleDisplayMode(.inline)
  }
}
