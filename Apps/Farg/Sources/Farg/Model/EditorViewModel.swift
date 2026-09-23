//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import FargMotionBlur
import Foundation
import StateGraph

/// The pure render inputs consumed by the interactive Preview sink.
///
/// LUT feature materialization is intentionally excluded. It touches the
/// filesystem-backed cache and therefore belongs to the main-actor compiler
/// after this graph has produced a stable value snapshot.
nonisolated struct EditorPreviewRenderPlan: Equatable, Sendable {

  /// The selected clip's source, color interpretation, and stabilization state.
  let clipInput: VideoClipRenderInput?

  /// The explicit conversion selected before the fixed LUT roles.
  let inputConversionMode: ColorGradeInputConversionMode

  /// The selected Base LUT. It participates only in Base LUT conversion mode.
  let baseLUT: LUT?

  /// The optional creative Look LUT.
  let lookLUT: LUT?

  /// Exposure evaluated before the tone curve and fixed grade.
  let exposure: ExposureAdjustment

  /// White balance evaluated before exposure.
  let whiteBalance: WhiteBalanceAdjustment

  /// The full authored tone curve retained for document compilation.
  let toneCurve: ToneCurveEditorValue

  /// Perceptual band corrections evaluated after Tone Curve and before the grade.
  let colorMixer: ColorMixerAdjustment

  /// Motion blur shared by every clip in the editor session.
  let motionBlur: MotionBlurSettings

  /// Film grain shared by every clip in the editor session.
  let grain: FilmGrainFeature

  /// The LUT catalog revision used to invalidate still-image previews.
  let libraryRevision: UInt

  /// Tone-curve changes that preserve the rendered identity are ignored by
  /// ``Equatable`` so a UI-only point identity update does not rebuild Preview.
  private var toneCurveRenderIdentity: ToneCurveRenderIdentity? {
    ToneCurveRenderIdentity(activeValue: toneCurve)
  }

  /// Compiles the fixed color-grade stages without touching LUT file bytes.
  var colorGradePipelinePlan: ColorGradePipelinePlan {
    get throws {
      try ColorGradePipelinePlan(
        inputConversionMode: inputConversionMode,
        baseLUT: baseLUT,
        lookLUT: lookLUT
      )
    }
  }

  static func == (
    lhs: EditorPreviewRenderPlan,
    rhs: EditorPreviewRenderPlan
  ) -> Bool {
    lhs.clipInput == rhs.clipInput
      && lhs.inputConversionMode == rhs.inputConversionMode
      && lhs.baseLUT == rhs.baseLUT
      && lhs.lookLUT == rhs.lookLUT
      && lhs.exposure == rhs.exposure
      && lhs.whiteBalance == rhs.whiteBalance
      && lhs.toneCurveRenderIdentity == rhs.toneCurveRenderIdentity
      && lhs.colorMixer == rhs.colorMixer
      && lhs.motionBlur == rhs.motionBlur
      && lhs.grain == rhs.grain
      && lhs.libraryRevision == rhs.libraryRevision
  }

  /// Chooses the narrowest Preview recipe update for one graph transition.
  func recipeChange(
    comparedTo previous: EditorPreviewRenderPlan
  ) -> VideoPreviewRecipeChange {
    guard
      clipInput == previous.clipInput,
      inputConversionMode == previous.inputConversionMode,
      baseLUT == previous.baseLUT,
      lookLUT == previous.lookLUT,
      libraryRevision == previous.libraryRevision
    else {
      return .complete
    }
    if motionBlur != previous.motionBlur {
      guard
        exposure == previous.exposure,
        whiteBalance == previous.whiteBalance,
        toneCurveRenderIdentity == previous.toneCurveRenderIdentity,
        colorMixer == previous.colorMixer,
        grain == previous.grain
      else {
        return .complete
      }
      return .motionBlur
    }
    return .parametricDocument
  }
}

/// Owns the authored state and long-lived collaborators for one Editor session.
///
/// `RootView` creates a new instance whenever the full-screen Editor is opened
/// and releases it when that presentation ends. The class uses `Identifiable`'s
/// default `ObjectIdentifier` identity, so presentation identity follows the
/// lifetime of this exact session object.
///
/// Application-scoped services are injected into the session but are not owned
/// by it. Authored values are separate graph nodes so each consumer observes
/// only the state it reads. `makeRenderRecipe(for:)` is the single boundary
/// that combines shared authored values with one clip's input interpretation.
@MainActor
final class EditorViewModel: GraphObject, Identifiable {

  /// Application-scoped LUT metadata and materialization cache.
  let library: LUTLibrary

  /// Application-scoped Files import preference.
  let defaultVideoFolder: DefaultVideoFolderStore

  /// Application-scoped sample sources used by Settings.
  let previewSamples: LUTPreviewSampleLibrary

  /// Preview subsystem whose lifecycle is limited to this editor session.
  let preview = VideoPreviewModel()

  /// LUT still-image cache whose lifecycle is limited to this editor session.
  let lutPreviewModels = LUTPreviewModelStore()

  /// Videos in picker order. Each clip owns its source-specific color metadata.
  @GraphStored private(set) var clips: [VideoClip] = []

  /// The clip currently shown by the preview.
  @GraphStored private(set) var selectedClipID: VideoClip.ID? = nil

  /// The selected clip's computed render input, if a clip is selected.
  ///
  /// Storing the nested node rather than the `VideoClip` object itself keeps
  /// the outer render rule independent of main-actor model isolation and means
  /// unselected clip changes do not invalidate the selected preview plan.
  @GraphStored private var selectedClipRenderInputNode: Computed<VideoClipRenderInput>? = nil

  /// The batch-shared Input strategy evaluated before Look.
  @GraphStored var inputConversionMode: ColorGradeInputConversionMode =
    .daVinciWideGamutIntermediate

  /// Stable identity of the batch-shared Base LUT, or `nil` for No Base LUT.
  @GraphStored var selectedBaseLUTID: LUT.ID? = nil

  /// Stable identity of the batch-shared Look LUT, or `nil` for No Look.
  @GraphStored var selectedLookLUTID: LUT.ID? = nil

  /// Exposure offset evaluated before Tone Curve and the fixed grade.
  @GraphStored var exposure: ExposureAdjustment = .neutral

  /// Batch-shared YRGB Tone Curve evaluated after Exposure and before the grade.
  @GraphStored var toneCurve: ToneCurveEditorValue = .neutral

  /// Batch-shared Color Mixer evaluated after Tone Curve and before the grade.
  @GraphStored var colorMixer: ColorMixerAdjustment = .neutral

  /// Relative white balance evaluated before Exposure, Tone Curve, and the grade.
  @GraphStored var whiteBalance: WhiteBalanceAdjustment = .neutral

  /// Optical Flow motion blur shared by every clip in the collection.
  @GraphStored var motionBlur: MotionBlurSettings = .disabled

  /// Identity-stable film-grain node shared by every clip in the collection.
  @GraphStored var grain: FilmGrainFeature = FilmGrainFeature(
    id: FeatureID(rawValue: "farg.film-grain")
  )

  /// A pure plan derived from graph nodes and consumed by Preview separately.
  @GraphComputed var previewRenderPlan: EditorPreviewRenderPlan

  /// Whether the session contains at least one video.
  var hasVideos: Bool { clips.isEmpty == false }

  /// Whether any imported source is still resolving its media content.
  var isPreparingClips: Bool {
    clips.contains(where: \.isPreparing)
  }

  /// Clips whose media content is ready for preview or export.
  var readyClips: [VideoClip] {
    clips.filter(\.isReady)
  }

  /// Whether every renderable clip can honor its authored stabilization state.
  ///
  /// An enabled clip is intentionally not exportable until analysis succeeds;
  /// otherwise a batch could silently omit the effect for only that source.
  var areReadyClipsPreparedForExport: Bool {
    readyClips.allSatisfy { $0.stabilization.isReadyForRendering }
  }

  /// The selected clip, or the first clip if no explicit selection exists.
  var selectedClip: VideoClip? {
    guard let selectedClipID else { return clips.first }
    return clips.first { $0.id == selectedClipID }
  }

  /// The selected clip's current position in picker order.
  var selectedClipIndex: Int? {
    guard let selectedClipID else { return nil }
    return clips.firstIndex { $0.id == selectedClipID }
  }

  /// Number of clips whose resolved content uses an HDR source color space.
  var hdrVideoCount: Int {
    clips.count { $0.content?.colorInfo.isHDR == true }
  }

  /// Ordered source and boundary diagnostics for the current color pipeline.
  var colorPipelineDiagnostics: EditorColorPipelineDiagnostics? {
    guard let plan = try? makeRenderPlan().colorGradePipelinePlan else {
      return nil
    }
    return EditorColorPipelineDiagnostics(
      pipelinePlan: plan,
      selectedSourceInput: selectedClip?.lutInputColorSpace,
      inferredSourceInput: selectedClip?.content?.inferredSourceColorSpace
    )
  }

  init(
    library: LUTLibrary,
    defaultVideoFolder: DefaultVideoFolderStore,
    previewSamples: LUTPreviewSampleLibrary,
    initialClips: [VideoClip],
    initialInputConversionMode: ColorGradeInputConversionMode =
      .daVinciWideGamutIntermediate,
    initialSelectedBaseLUTID: LUT.ID? = nil,
    initialSelectedLookLUTID: LUT.ID? = nil
  ) {
    self.library = library
    self.defaultVideoFolder = defaultVideoFolder
    self.previewSamples = previewSamples
    self.clips = initialClips
    self.selectedClipID = initialClips.first?.id
    self.inputConversionMode = initialInputConversionMode
    self.selectedBaseLUTID = initialSelectedBaseLUTID.flatMap { id in
      guard let lut = library.lut(id: id) else { return nil }
      return lut.editorRenderMode == nil ? nil : lut.id
    }
    self.selectedLookLUTID = initialSelectedLookLUTID.flatMap { id in
      guard let lut = library.lut(id: id) else { return nil }
      return lut.editorRenderMode == nil ? nil : lut.id
    }
    self.selectedClipRenderInputNode = initialClips.first?.renderInputNode

    let selectedClipRenderInputNode = self.$selectedClipRenderInputNode
    let libraryNodes = library.renderGraphNodes
    let inputConversionMode = self.$inputConversionMode
    let selectedBaseLUTID = self.$selectedBaseLUTID
    let selectedLookLUTID = self.$selectedLookLUTID
    let exposure = self.$exposure
    let toneCurve = self.$toneCurve
    let colorMixer = self.$colorMixer
    let whiteBalance = self.$whiteBalance
    let motionBlur = self.$motionBlur
    let grain = self.$grain
    let libraryRevision = libraryNodes.revision
    self.$previewRenderPlan = .init(name: "previewRenderPlan") {
      [
        selectedClipRenderInputNode, libraryNodes, inputConversionMode,
        selectedBaseLUTID, selectedLookLUTID, exposure, toneCurve,
        colorMixer, whiteBalance, motionBlur, grain, libraryRevision,
      ] _ in
      let clipInput = selectedClipRenderInputNode.wrappedValue?.wrappedValue
      let baseLUT = selectedBaseLUTID.wrappedValue.flatMap { id in
        libraryNodes.luts.wrappedValue.first { $0.id == id }
      }
      let lookLUT = selectedLookLUTID.wrappedValue.flatMap { id in
        libraryNodes.luts.wrappedValue.first { $0.id == id }
      }
      return EditorPreviewRenderPlan(
        clipInput: clipInput,
        inputConversionMode: inputConversionMode.wrappedValue,
        baseLUT: baseLUT,
        lookLUT: lookLUT,
        exposure: exposure.wrappedValue,
        whiteBalance: whiteBalance.wrappedValue,
        toneCurve: toneCurve.wrappedValue,
        colorMixer: colorMixer.wrappedValue,
        motionBlur: motionBlur.wrappedValue,
        grain: grain.wrappedValue,
        libraryRevision: libraryRevision.wrappedValue
      )
    }
  }

  /// Reattaches the outer graph to the selected clip's computed input node.
  private func updateSelectedClipRenderInputNode() {
    selectedClipRenderInputNode = selectedClip?.renderInputNode
  }

  /// Builds a pure render plan for the selected clip or an export clip.
  ///
  /// Export may ask for a clip other than the selected one, so it cannot use
  /// the session's selected-node projection directly. It still uses the same
  /// value-level plan builder as Preview to keep the recipe contract aligned.
  func makeRenderPlan(for clip: VideoClip? = nil) -> EditorPreviewRenderPlan {
    let resolvedClip = clip ?? selectedClip
    return Self.makeRenderPlan(
      clipInput: resolvedClip?.renderInput,
      luts: library.luts,
      inputConversionMode: inputConversionMode,
      selectedBaseLUTID: selectedBaseLUTID,
      selectedLookLUTID: selectedLookLUTID,
      exposure: exposure,
      whiteBalance: whiteBalance,
      toneCurve: toneCurve,
      colorMixer: colorMixer,
      motionBlur: motionBlur,
      grain: grain,
      libraryRevision: library.revision
    )
  }

  /// Applies a graph-produced plan at the one imperative Preview boundary.
  ///
  /// `sourceChanged` is supplied by the graph-tracking sink because loading a
  /// source replaces the player topology, while all other changes can reuse the
  /// source-owned Preview state.
  @discardableResult
  func applyPreviewRenderPlan(
    _ plan: EditorPreviewRenderPlan,
    sourceChanged: Bool = false,
    change: VideoPreviewRecipeChange = .complete
  ) -> String? {
    guard
      let clipInput = plan.clipInput,
      let source = clipInput.source,
      let colorInfo = clipInput.colorInfo
    else {
      preview.clear()
      return nil
    }

    if sourceChanged {
      preview.load(source)
    }

    do {
      let recipe = try makeRenderRecipe(
        from: plan,
        requiresReadyStabilization: false
      )
      preview.apply(
        recipe: recipe,
        for: source,
        colorInfo: colorInfo,
        change: change
      )
      return nil
    } catch {
      preview.failCurrentRender(error)
      return error.localizedDescription
    }
  }

  /// Synchronizes the still-image cache from the same graph snapshot used by
  /// Preview and updates the current LUT context without reading graph state in
  /// the callback itself.
  func synchronizeLUTPreviewModels(for plan: EditorPreviewRenderPlan) {
    lutPreviewModels.synchronize(lutIDs: library.luts.map(\.id))
    updateLUTPreviewContext(for: plan)
  }

  /// Updates the still-image cache context from a frozen render plan.
  func updateLUTPreviewContext(for plan: EditorPreviewRenderPlan) {
    lutPreviewModels.updateContext(
      LUTPreviewContextID(
        sourceID: preview.lutPreviewSource?.id,
        libraryRevision: plan.libraryRevision,
        exposureEV: plan.exposure.ev,
        whiteBalanceTemperature: plan.whiteBalance.temperature,
        whiteBalanceTint: plan.whiteBalance.tint,
        toneCurveIdentity: ToneCurveRenderIdentity(
          activeValue: plan.toneCurve
        ),
        colorMixerIdentity: ColorMixerRenderIdentity(
          activeAdjustment: plan.colorMixer,
          algorithm: .oklch
        ),
        lutInputColorSpace: plan.clipInput?.lutInputColorSpace
      )
    )
  }

  /// Adds videos without disturbing the clip currently being evaluated.
  func append(clips newClips: [VideoClip]) {
    guard newClips.isEmpty == false else { return }
    let shouldSelectFirstClip = clips.isEmpty
    clips.append(contentsOf: newClips)
    if shouldSelectFirstClip {
      selectedClipID = newClips[0].id
      updateSelectedClipRenderInputNode()
    }
  }

  /// Selects a clip only when it belongs to this editor session.
  func selectClip(id: VideoClip.ID) {
    guard clips.contains(where: { $0.id == id }) else { return }
    selectedClipID = id
    updateSelectedClipRenderInputNode()
  }

  /// Removes one clip and keeps selection on the nearest surviving neighbor.
  func removeClip(id: VideoClip.ID) {
    guard let removedIndex = clips.firstIndex(where: { $0.id == id }) else {
      return
    }
    clips[removedIndex].stabilization.clearForRemoval()
    let wasSelected = selectedClipID == id
    clips.remove(at: removedIndex)

    guard clips.isEmpty == false else {
      selectedClipID = nil
      selectedClipRenderInputNode = nil
      return
    }
    if wasSelected {
      selectedClipID = clips[min(removedIndex, clips.count - 1)].id
      updateSelectedClipRenderInputNode()
    }
  }

  /// Removes unresolved clips belonging to one cancelled or failed import.
  func removeClips(ids: Set<VideoClip.ID>) {
    guard ids.isEmpty == false else { return }
    let selectedID = selectedClipID
    for clip in clips where ids.contains(clip.id) {
      clip.stabilization.clearForRemoval()
    }
    clips.removeAll { ids.contains($0.id) }

    if let selectedID, ids.contains(selectedID) {
      selectedClipID = clips.first?.id
      updateSelectedClipRenderInputNode()
    }
  }

  /// Cancels analysis and releases per-source caches when editing is discarded.
  func clearStabilizationState() {
    for clip in clips {
      clip.stabilization.clearForRemoval()
    }
  }

  /// Clears Base or Look selections removed from the renderable library.
  func reconcileSelectedLUTs() {
    selectedBaseLUTID = reconciledLUTID(selectedBaseLUTID)
    selectedLookLUTID = reconciledLUTID(selectedLookLUTID)
  }

  private func reconciledLUTID(_ id: LUT.ID?) -> LUT.ID? {
    guard
      let id,
      let lut = library.lut(id: id),
      lut.editorRenderMode != nil
    else {
      return nil
    }
    return id
  }

  /// Snapshots the complete render recipe for one clip.
  ///
  /// Passing `nil` uses the selected clip, which keeps existing Preview callers
  /// concise. While source analysis is still pending, Preview omits only
  /// Stabilization so the existing frame and all other authored effects remain
  /// usable. Export passes `requiresReadyStabilization` so a mixed-camera batch
  /// can never silently omit an enabled effect.
  func makeRenderRecipe(
    for clip: VideoClip? = nil,
    requiresReadyStabilization: Bool = false
  ) throws -> FargVideoRenderRecipe {
    try makeRenderRecipe(
      from: makeRenderPlan(for: clip),
      requiresReadyStabilization: requiresReadyStabilization
    )
  }

  /// Materializes a pure plan into Brightroom features and temporal settings.
  ///
  /// This is intentionally separate from ``previewRenderPlan``. The graph
  /// remains a deterministic value computation, while LUT bytes are loaded
  /// lazily here and retained by the library's bounded materialization cache.
  private func makeRenderRecipe(
    from plan: EditorPreviewRenderPlan,
    requiresReadyStabilization: Bool
  ) throws -> FargVideoRenderRecipe {
    let selectedSourceInputColorSpace = plan.clipInput?.lutInputColorSpace
    let colorGradePipeline = try plan.colorGradePipelinePlan
    let usesInputColorTransform: Bool = {
      switch colorGradePipeline.inputConversionMode {
      case .baseLUT:
        return false
      case .noConversion, .daVinciWideGamutIntermediate:
        return selectedSourceInputColorSpace?.cameraLogSpecification != nil
      }
    }()
    let effectiveSourceInputColorSpace =
      usesInputColorTransform ? selectedSourceInputColorSpace : nil
    return FargVideoRenderRecipe(
      document: try makeDocument(
        for: plan,
        sourceInputColorSpace: effectiveSourceInputColorSpace,
        colorGradePipeline: colorGradePipeline
      ),
      motionBlur: plan.motionBlur,
      stabilization: try makeStabilizationRecipe(
        for: plan.clipInput,
        requiresReadyAnalysis: requiresReadyStabilization
      ),
      outputColorSpace:
        usesInputColorTransform || colorGradePipeline.isActive
        ? .rec709
        : nil,
      lutInputColorSpace: effectiveSourceInputColorSpace,
      colorGradePipeline: colorGradePipeline,
      usesInputColorTransform: usesInputColorTransform
    )
  }

  /// Freezes one enabled clip's ready analysis without retaining runtime work.
  private func makeStabilizationRecipe(
    for clipInput: VideoClipRenderInput?,
    requiresReadyAnalysis: Bool
  ) throws -> FargVideoStabilizationRecipe? {
    guard let clipInput, let sourceID = clipInput.source?.id else {
      return nil
    }
    guard clipInput.stabilizationIsEnabled else { return nil }
    guard let configuration = clipInput.stabilizationConfiguration,
      configuration.sourceID == sourceID
    else {
      if requiresReadyAnalysis {
        throw EditorRenderRecipeError.stabilizationAnalysisNotReady
      }
      return nil
    }
    return FargVideoStabilizationRecipe(
      analysis: configuration.analysis,
      settings: configuration.settings
    )
  }

  /// Compiles the current single-frame adjustments in their evaluation order.
  ///
  /// The CST strategy decodes an explicit Video Input before the shared
  /// pre-Look adjustments. Base LUT instead keeps source values unmanaged
  /// through those adjustments and does not insert the Video Input transform.
  /// The selected Input strategy and Look then evaluate before Film Grain.
  private func makeDocument(
    for plan: EditorPreviewRenderPlan,
    sourceInputColorSpace: ColorSpaceDescriptor?,
    colorGradePipeline: ColorGradePipelinePlan
  ) throws -> EditingDocument {
    var features: [MainFeature] = []
    if let sourceInputColorSpace,
      sourceInputColorSpace.cameraLogSpecification != nil
    {
      features.append(
        .effect(
          CameraLogDecodeFeature(inputColorSpace: sourceInputColorSpace)
        )
      )
    }
    features.append(.effect(plan.whiteBalance.feature))
    features.append(.effect(plan.exposure.feature))
    features.append(
      .effect(ToneCurveFeature(id: FeatureID(rawValue: "farg.tone-curve"), value: plan.toneCurve)))
    features.append(
      .effect(
        ColorMixerFeature(
          id: FeatureID(rawValue: "farg.color-mixer"),
          adjustment: plan.colorMixer,
          algorithm: .oklch
        ))
    )

    if colorGradePipeline.isActive {
      let baseFeature: ColorCubeFeature?
      if colorGradePipeline.operations.contains(.applyLUT(.base)),
        let baseLUT = colorGradePipeline.baseLUT
      {
        baseFeature = try library.feature(for: baseLUT, amount: 1)
      } else {
        baseFeature = nil
      }
      let lookFeature: ColorCubeFeature?
      if colorGradePipeline.operations.contains(.applyLUT(.look)),
        let lookLUT = colorGradePipeline.lookLUT
      {
        lookFeature = try library.feature(for: lookLUT, amount: 1)
      } else {
        lookFeature = nil
      }
      features.append(
        .effect(
          ColorGradePipelineFeature(
            plan: colorGradePipeline,
            baseLUT: baseFeature,
            lookLUT: lookFeature
          )
        )
      )
    }
    features.append(.effect(plan.grain))
    return EditingDocument(mainTree: MainTree(features: features))
  }

  /// Combines graph node values without touching the LUT filesystem cache.
  private nonisolated static func makeRenderPlan(
    clipInput: VideoClipRenderInput?,
    luts: [LUT],
    inputConversionMode: ColorGradeInputConversionMode,
    selectedBaseLUTID: LUT.ID?,
    selectedLookLUTID: LUT.ID?,
    exposure: ExposureAdjustment,
    whiteBalance: WhiteBalanceAdjustment,
    toneCurve: ToneCurveEditorValue,
    colorMixer: ColorMixerAdjustment,
    motionBlur: MotionBlurSettings,
    grain: FilmGrainFeature,
    libraryRevision: UInt
  ) -> EditorPreviewRenderPlan {
    let baseLUT = selectedBaseLUTID.flatMap { id in
      luts.first { $0.id == id }
    }
    let lookLUT = selectedLookLUTID.flatMap { id in
      luts.first { $0.id == id }
    }
    return EditorPreviewRenderPlan(
      clipInput: clipInput,
      inputConversionMode: inputConversionMode,
      baseLUT: baseLUT,
      lookLUT: lookLUT,
      exposure: exposure,
      whiteBalance: whiteBalance,
      toneCurve: toneCurve,
      colorMixer: colorMixer,
      motionBlur: motionBlur,
      grain: grain,
      libraryRevision: libraryRevision
    )
  }
}

/// Failures that prevent the editor from freezing its latest authored recipe.
private nonisolated enum EditorRenderRecipeError: LocalizedError, Sendable {
  /// Stabilization is enabled but has not produced source-matched analysis.
  case stabilizationAnalysisNotReady

  var errorDescription: String? {
    switch self {
    case .stabilizationAnalysisNotReady:
      return "Stabilization must finish analyzing this video before it can be rendered."
    }
  }
}
