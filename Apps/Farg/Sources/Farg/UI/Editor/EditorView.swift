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
          canExport:
            viewModel.hasVideos
            && viewModel.isPreparingClips == false
            && viewModel.areReadyClipsPreparedForExport
            && preview.renderState == .ready
            && preview.isLatestRecipeReady,
          canShowVideoInformation: viewModel.selectedClip?.content != nil,
          onDiscard: finishEditing,
          onShowSettings: { isSettingsPresented = true },
          onShowVideoInformation: showSelectedVideoInformation,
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
      .onChange(of: viewModel.selectedClip?.lutInputColorProfile) { _, _ in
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
      whiteBalance: viewModel.$whiteBalance.binding,
      exposure: viewModel.$exposure.binding,
      toneCurve: viewModel.$toneCurve.binding,
      motionBlur: viewModel.$motionBlur.binding,
      grain: viewModel.$grain.binding,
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
        lutInputColorProfile:
          viewModel.selectedClip?.lutInputColorProfile ?? .asRecorded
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
  let onDiscard: @MainActor @Sendable () -> Void
  let onShowSettings: @MainActor @Sendable () -> Void
  let onShowVideoInformation: @MainActor @Sendable () -> Void
  let onExport: @MainActor @Sendable () -> Void

  func body(content: Content) -> some View {
    content.toolbar {
      EditorToolbarContent(
        canExport: canExport,
        canShowVideoInformation: canShowVideoInformation,
        onDiscard: onDiscard,
        onShowSettings: onShowSettings,
        onShowVideoInformation: onShowVideoInformation,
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

/// Binds the LUT control to session graph state at the edge of the display tree.
private struct EditorLUTStripBindingView: View {

  @Environment(EditorViewModel.self) private var viewModel

  let contentPadding: CGFloat
  let source: LUTPreviewSourceImage?
  let whiteBalance: WhiteBalanceAdjustment
  let exposure: ExposureAdjustment
  let toneCurve: ToneCurveEditorValue

  var body: some View {
    LUTStripView(
      contentPadding: contentPadding,
      library: viewModel.library,
      source: source,
      whiteBalance: whiteBalance,
      exposure: exposure,
      toneCurve: toneCurve,
      lutInputColorProfile:
        viewModel.selectedClip?.lutInputColorProfile ?? .asRecorded,
      _selectedLUTID: viewModel.$selectedLUTID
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
        hasSelectedLUT: viewModel.selectedLUTID != nil
      )
      .padding(.horizontal, contentPadding)
    }
  }
}

/// Authors the selected video's source interpretation for LUT evaluation.
private struct EditorLUTInputControls: View {

  @Bindable var clip: VideoClip
  let hasSelectedLUT: Bool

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

      Picker(
        "LUT Input",
        selection: $clip.lutInputColorProfile
      ) {
        Text(LUTInputColorProfile.asRecorded.title)
          .tag(LUTInputColorProfile.asRecorded)

        ForEach(LUTInputColorProfile.Manufacturer.allCases) { manufacturer in
          Section {
            ForEach(manufacturer.profiles) { profile in
              Text(profile.title).tag(profile)
            }
          } header: {
            Text(manufacturer.title)
          }
        }
      }
      .pickerStyle(.menu)
      .accessibilityIdentifier("lut-input-color-profile-picker")

      VStack(alignment: .leading, spacing: 4) {
        Text(clip.lutInputColorProfile.title)
          .font(.callout.weight(.medium))

        Text(clip.lutInputColorProfile.detail)
          .font(.caption)
          .foregroundStyle(.secondary)
      }

      if clip.lutInputColorProfile.hasAnalyticTransform {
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

/// Places the selected preview above or beside the shared batch inspector.
private struct EditorLayout: View {

  @State var hasAppeared: Bool = false
  @State private var effectTabBarHeight: CGFloat = 0

  let preview: VideoPreviewModel
  let lutPreviewSource: LUTPreviewSourceImage?
  let clips: [VideoClip]
  let selectedClipID: VideoClip.ID?
  let hdrVideoCount: Int
  @Binding var whiteBalance: WhiteBalanceAdjustment
  @Binding var exposure: ExposureAdjustment
  @Binding var toneCurve: ToneCurveEditorValue
  @Binding var motionBlur: MotionBlurSettings
  @Binding var grain: FilmGrainFeature
  @Binding var selectedEffect: EditorEffectTab
  let onSelectClip: @MainActor @Sendable (VideoClip.ID) -> Void
  let onRemoveClip: @MainActor @Sendable (VideoClip.ID) -> Void
  let onSelectPhotos: @MainActor @Sendable () -> Void
  let onSelectFiles: @MainActor @Sendable () -> Void

  var body: some View {
    VStack(spacing: 0) {

      EditorPreviewStage(preview: preview)
        .frame(
          minWidth: 0,
          maxWidth: .infinity,
          minHeight: 120,
          maxHeight: .infinity
        )
        .padding(16)

      // The lower panel contains its own vertical control scroller. Keeping it
      // in the available layout proposal prevents a tall control such as Curve
      // from expanding the whole editor beyond the persistent bottom toolbar.
      EditorLowerPanel(
        controlBottomInset: effectTabBarHeight,
        clips: clips,
        selectedClipID: selectedClipID,
        hdrVideoCount: hdrVideoCount,
        lutPreviewSource: lutPreviewSource,
        whiteBalance: $whiteBalance,
        exposure: $exposure,
        toneCurve: $toneCurve,
        motionBlur: $motionBlur,
        grain: $grain,
        selectedEffect: $selectedEffect,
        onSelectClip: onSelectClip,
        onRemoveClip: onRemoveClip,
        onSelectPhotos: onSelectPhotos,
        onSelectFiles: onSelectFiles
      )
    }
    .background(
      Rectangle()
        .foregroundStyle(.background)
    )
    .clipShape(
      RoundedRectangle(cornerRadius: 34)
    )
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
    .onAppear {
      hasAppeared = true
    }
  }
}

/// Displays the live video for the editor's current nonempty collection.
private struct EditorPreviewStage: View {

  let preview: VideoPreviewModel

  var body: some View {
    EditorVideoPlayer(model: preview)
  }
}

/// Separates the fixed video collection from the scrollable edit controls.
private struct EditorLowerPanel: View {

  /// Extra scrollable space that keeps the final control above the fixed toolbar.
  let controlBottomInset: CGFloat
  let clips: [VideoClip]
  let selectedClipID: VideoClip.ID?
  let hdrVideoCount: Int
  let lutPreviewSource: LUTPreviewSourceImage?
  @Binding var whiteBalance: WhiteBalanceAdjustment
  @Binding var exposure: ExposureAdjustment
  @Binding var toneCurve: ToneCurveEditorValue
  @Binding var motionBlur: MotionBlurSettings
  @Binding var grain: FilmGrainFeature
  @Binding var selectedEffect: EditorEffectTab
  let onSelectClip: @MainActor @Sendable (VideoClip.ID) -> Void
  let onRemoveClip: @MainActor @Sendable (VideoClip.ID) -> Void
  let onSelectPhotos: @MainActor @Sendable () -> Void
  let onSelectFiles: @MainActor @Sendable () -> Void

  var body: some View {
    EditorLowerPanelContent(
      contentPadding: 16,
      controlBottomInset: controlBottomInset,
      clips: clips,
      selectedClipID: selectedClipID,
      hdrVideoCount: hdrVideoCount,
      lutPreviewSource: lutPreviewSource,
      whiteBalance: $whiteBalance,
      exposure: $exposure,
      toneCurve: $toneCurve,
      motionBlur: $motionBlur,
      grain: $grain,
      selectedEffect: $selectedEffect,
      onSelectClip: onSelectClip,
      onRemoveClip: onRemoveClip,
      onSelectPhotos: onSelectPhotos,
      onSelectFiles: onSelectFiles
    )
  }

  /// Composes Videos and EditControl as independent siblings.
  private struct EditorLowerPanelContent: View {

    let contentPadding: CGFloat
    let controlBottomInset: CGFloat
    let clips: [VideoClip]
    let selectedClipID: VideoClip.ID?
    let hdrVideoCount: Int
    let lutPreviewSource: LUTPreviewSourceImage?
    @Binding var whiteBalance: WhiteBalanceAdjustment
    @Binding var exposure: ExposureAdjustment
    @Binding var toneCurve: ToneCurveEditorValue
    @Binding var motionBlur: MotionBlurSettings
    @Binding var grain: FilmGrainFeature
    @Binding var selectedEffect: EditorEffectTab
    let onSelectClip: @MainActor @Sendable (VideoClip.ID) -> Void
    let onRemoveClip: @MainActor @Sendable (VideoClip.ID) -> Void
    let onSelectPhotos: @MainActor @Sendable () -> Void
    let onSelectFiles: @MainActor @Sendable () -> Void

    var body: some View {
      VStack(spacing: 0) {
        VideoBatchStripView(
          contentPadding: contentPadding,
          clips: clips,
          selectedClipID: selectedClipID,
          onSelectClip: onSelectClip,
          onRemoveClip: onRemoveClip,
          onSelectPhotos: onSelectPhotos,
          onSelectFiles: onSelectFiles
        )
        .padding(.vertical, contentPadding)

        EditorEditControl(
          contentPadding: contentPadding,
          controlBottomInset: controlBottomInset,
          videoCount: clips.count,
          hdrVideoCount: hdrVideoCount,
          lutPreviewSource: lutPreviewSource,
          whiteBalance: $whiteBalance,
          exposure: $exposure,
          toneCurve: $toneCurve,
          motionBlur: $motionBlur,
          grain: $grain,
          selectedEffect: $selectedEffect
        )
      }
    }
  }

  /// Owns the effect tabs below the fixed video collection.
  private struct EditorEditControl: View {

    let contentPadding: CGFloat
    let controlBottomInset: CGFloat
    let videoCount: Int
    let hdrVideoCount: Int
    let lutPreviewSource: LUTPreviewSourceImage?
    @Binding var whiteBalance: WhiteBalanceAdjustment
    @Binding var exposure: ExposureAdjustment
    @Binding var toneCurve: ToneCurveEditorValue
    @Binding var motionBlur: MotionBlurSettings
    @Binding var grain: FilmGrainFeature
    @Binding var selectedEffect: EditorEffectTab

    var body: some View {
      ScrollView {
        EditorControlContent(
          contentPadding: contentPadding,
          selectedEffect: selectedEffect,
          videoCount: videoCount,
          hdrVideoCount: hdrVideoCount,
          lutPreviewSource: lutPreviewSource,
          whiteBalance: $whiteBalance,
          exposure: $exposure,
          toneCurve: $toneCurve,
          motionBlur: $motionBlur,
          grain: $grain
        )
        .padding(.top, contentPadding)
        // `safeAreaInset` protects the viewport, while this trailing space
        // lets the final control scroll completely above the fixed toolbar.
        .padding(.bottom, contentPadding + controlBottomInset)
      }
      .scrollBounceBehavior(.basedOnSize)

    }

    /// Orders effect-specific controls and the shared export summary.
    fileprivate struct EditorControlContent: View {

      let contentPadding: CGFloat
      let selectedEffect: EditorEffectTab
      let videoCount: Int
      let hdrVideoCount: Int
      let lutPreviewSource: LUTPreviewSourceImage?
      @Binding var whiteBalance: WhiteBalanceAdjustment
      @Binding var exposure: ExposureAdjustment
      @Binding var toneCurve: ToneCurveEditorValue
      @Binding var motionBlur: MotionBlurSettings
      @Binding var grain: FilmGrainFeature

      var body: some View {
        ZStack(alignment: .topLeading) {
          switch selectedEffect {
          case .lutInput:
            EditorLUTInputBindingView(contentPadding: contentPadding)
              .transition(.opacity)

          case .lut:
            EditorLUTStripBindingView(
              contentPadding: contentPadding,
              source: lutPreviewSource,
              whiteBalance: whiteBalance,
              exposure: exposure,
              toneCurve: toneCurve
            )
            .transition(.opacity)

          case .whiteBalance:
            EditorWhiteBalanceControls(whiteBalance: $whiteBalance)
              .padding(.horizontal, contentPadding)
              .transition(.opacity)

          case .exposure:
            EditorExposureControls(exposure: $exposure)
              .padding(.horizontal, contentPadding)
              .transition(.opacity)

          case .toneCurve:
            ToneCurveEditor(value: $toneCurve)
              .padding(.horizontal, contentPadding)
              .transition(.opacity)

          case .stabilization:
            EditorStabilizationBindingView()
              .padding(.horizontal, contentPadding)
              .transition(.opacity)

          case .motionBlur:
            EditorMotionBlurControls(settings: $motionBlur)
              .padding(.horizontal, contentPadding)
              .transition(.opacity)

          case .grain:
            EditorGrainControls(settings: $grain)
              .padding(.horizontal, contentPadding)
              .transition(.opacity)
          }
        }
        .animation(.smooth, value: selectedEffect)
      }
    }

    /// Authors relative Temperature and Tint before Exposure, Curve, and LUT.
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

          VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
              Text("Temperature")
                .font(.caption)
                .foregroundStyle(.secondary)

              Spacer(minLength: 12)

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
            }

            Slider(
              value: $whiteBalance.temperature,
              in: WhiteBalanceAdjustment.supportedTemperatureRange,
              step: WhiteBalanceAdjustment.temperatureStep
            )
            .tint(.primary)
            .accessibilityLabel("Temperature")
            .accessibilityValue(
              Text(
                "\(whiteBalance.temperature, format: .number.sign(strategy: .always(includingZero: false)).precision(.fractionLength(0))) K"
              )
            )
            .accessibilityIdentifier("white-balance-temperature-slider")

            HStack {
              Text("Cool")
              Spacer()
              Text("Warm")
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
          }

          VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
              Text("Tint")
                .font(.caption)
                .foregroundStyle(.secondary)

              Spacer(minLength: 12)

              Text(
                whiteBalance.tint,
                format: .number
                  .sign(strategy: .always(includingZero: false))
                  .precision(.fractionLength(0))
              )
              .font(.caption)
              .monospacedDigit()
              .foregroundStyle(.primary)
            }

            Slider(
              value: $whiteBalance.tint,
              in: WhiteBalanceAdjustment.supportedTintRange,
              step: WhiteBalanceAdjustment.tintStep
            )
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

            HStack {
              Text("Green")
              Spacer()
              Text("Magenta")
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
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

          Slider(
            value: $exposure.ev,
            in: ExposureAdjustment.supportedEVRange,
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

            Slider(
              value: strength,
              in: strengthRange,
              step: 1
            )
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

            Slider(
              value: intensity,
              in: valueRange,
              step: 1
            )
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

            Slider(
              value: size,
              in: valueRange,
              step: 1
            )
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
  /// Finishes the editor after the user selects the destructive discard action.
  let onDiscard: @MainActor @Sendable () -> Void
  let onShowSettings: @MainActor @Sendable () -> Void
  let onShowVideoInformation: @MainActor @Sendable () -> Void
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
