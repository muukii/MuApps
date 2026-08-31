//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import FargMotionBlur
import Foundation
import StateGraph
import ToneCurveCore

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

  /// Intensities at or below this value omit the LUT from the recipe.
  private static let minimumAmount = 0.001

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

  /// Stable identifier of the batch-shared LUT. `nil` means no LUT.
  ///
  /// Per-clip source interpretation changes how pixels enter the linear
  /// working space. The LUT's own contract separately defines the cube input.
  @GraphStored var selectedLUTID: LUT.ID? = nil

  /// LUT intensity, where zero is the original image and one is the full LUT.
  @GraphStored var amount: Double = 1

  /// Exposure offset evaluated before Tone Curve and the selected LUT.
  @GraphStored var exposure: ExposureAdjustment = .neutral

  /// Batch-shared YRGB Tone Curve evaluated after Exposure and before the LUT.
  @GraphStored var toneCurve: ToneCurveEditorValue = .neutral

  /// Relative white balance evaluated before Exposure, Tone Curve, and the LUT.
  @GraphStored var whiteBalance: WhiteBalanceAdjustment = .neutral

  /// Optical Flow motion blur shared by every clip in the collection.
  @GraphStored var motionBlur: MotionBlurSettings = .disabled

  /// Identity-stable film-grain node shared by every clip in the collection.
  @GraphStored var grain: FilmGrainFeature = FilmGrainFeature(
    id: FeatureID(rawValue: "farg.film-grain")
  )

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

  /// Source and contract warnings for the selected LUT against this video.
  var selectedLUTDiagnostics: EditorLUTDiagnostics? {
    guard
      let selectedLUTID,
      let lut = library.lut(id: selectedLUTID)
    else {
      return nil
    }
    return EditorLUTDiagnostics(
      lut: lut,
      selectedSourceInput: selectedClip?.lutInputColorSpace,
      inferredSourceInput: selectedClip?.content?.inferredSourceColorSpace
    )
  }

  init(
    library: LUTLibrary,
    defaultVideoFolder: DefaultVideoFolderStore,
    previewSamples: LUTPreviewSampleLibrary,
    initialClips: [VideoClip],
    initialSelectedLUTID: LUT.ID? = nil
  ) {
    self.library = library
    self.defaultVideoFolder = defaultVideoFolder
    self.previewSamples = previewSamples
    self.clips = initialClips
    self.selectedClipID = initialClips.first?.id
    self.selectedLUTID = initialSelectedLUTID.flatMap { id in
      guard let lut = library.lut(id: id) else { return nil }
      return lut.editorRenderMode == nil ? nil : lut.id
    }
  }

  /// Adds videos without disturbing the clip currently being evaluated.
  func append(clips newClips: [VideoClip]) {
    guard newClips.isEmpty == false else { return }
    let shouldSelectFirstClip = clips.isEmpty
    clips.append(contentsOf: newClips)
    if shouldSelectFirstClip {
      selectedClipID = newClips[0].id
    }
  }

  /// Selects a clip only when it belongs to this editor session.
  func selectClip(id: VideoClip.ID) {
    guard clips.contains(where: { $0.id == id }) else { return }
    selectedClipID = id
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
      return
    }
    if wasSelected {
      selectedClipID = clips[min(removedIndex, clips.count - 1)].id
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
    }
  }

  /// Cancels analysis and releases per-source caches when editing is discarded.
  func clearStabilizationState() {
    for clip in clips {
      clip.stabilization.clearForRemoval()
    }
  }

  /// Clears a selection whose LUT was removed or has no Editor render mode.
  func reconcileSelectedLUT() {
    guard let selectedLUTID else { return }
    guard
      let lut = library.lut(id: selectedLUTID),
      lut.editorRenderMode != nil
    else {
      self.selectedLUTID = nil
      return
    }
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
    let resolvedClip = clip ?? selectedClip
    let sourceInputColorSpace = resolvedClip?.lutInputColorSpace
    let selectedLUT = selectedLUTID.flatMap(library.lut(id:))
    let activeLUT = amount > Self.minimumAmount ? selectedLUT : nil
    let lutRenderMode: LUTEditorRenderMode?
    if let activeLUT {
      guard let renderMode = activeLUT.editorRenderMode else {
        throw EditorRenderRecipeError.lutColorSpaceContractNotReady(
          activeLUT.name
        )
      }
      lutRenderMode = renderMode
    } else {
      lutRenderMode = nil
    }
    let lutExpectedInputColorSpace: ColorSpaceDescriptor?
    switch lutRenderMode {
    case .colorManaged(let contract):
      lutExpectedInputColorSpace = contract.inputColorSpace
    case .unmanaged, nil:
      lutExpectedInputColorSpace = nil
    }
    let usesInputColorTransform =
      sourceInputColorSpace?.cameraLogSpecification != nil && activeLUT != nil
    return FargVideoRenderRecipe(
      document: try makeDocument(
        sourceInputColorSpace: sourceInputColorSpace,
        activeLUT: activeLUT,
        lutRenderMode: lutRenderMode
      ),
      motionBlur: motionBlur,
      stabilization: try makeStabilizationRecipe(
        for: resolvedClip,
        requiresReadyAnalysis: requiresReadyStabilization
      ),
      lutOutputColorSpace: activeLUT == nil ? nil : .rec709,
      lutInputColorSpace: sourceInputColorSpace,
      lutExpectedInputColorSpace: lutExpectedInputColorSpace,
      usesInputColorTransform: usesInputColorTransform
    )
  }

  /// Freezes one enabled clip's ready analysis without retaining runtime work.
  private func makeStabilizationRecipe(
    for clip: VideoClip?,
    requiresReadyAnalysis: Bool
  ) throws -> FargVideoStabilizationRecipe? {
    guard let clip, let content = clip.content else { return nil }
    guard clip.stabilization.isEnabled else { return nil }
    guard
      let configuration = clip.stabilization.renderConfiguration(
        for: content.source.id
      )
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
  /// An analytic source interpretation decodes before the shared linear
  /// adjustments. A resolved contract defines both cube boundaries. Unknown
  /// uses the pre-contract compatibility path and remains visibly diagnosed in
  /// the Editor rather than being mistaken for a confirmed color contract.
  private func makeDocument(
    sourceInputColorSpace: ColorSpaceDescriptor?,
    activeLUT: LUT?,
    lutRenderMode: LUTEditorRenderMode?
  ) throws -> EditingDocument {
    var features: [MainFeature] = []
    if let sourceInputColorSpace,
      sourceInputColorSpace.cameraLogSpecification != nil,
      activeLUT != nil
    {
      features.append(
        .effect(
          CameraLogDecodeFeature(inputColorSpace: sourceInputColorSpace)
        )
      )
    }
    features.append(.effect(whiteBalance.feature))
    features.append(.effect(exposure.feature))
    features.append(.effect(FargToneCurveFeature(value: toneCurve)))

    if let activeLUT, let lutRenderMode {
      switch lutRenderMode {
      case .unmanaged:
        if sourceInputColorSpace?.cameraLogSpecification != nil {
          let lut = try library.feature(for: activeLUT, amount: 1)
          features.append(
            .effect(
              DaVinciIntermediateLUTFeature(lut: lut, amount: amount)
            )
          )
        } else {
          features.append(
            .effect(try library.feature(for: activeLUT, amount: amount))
          )
        }
      case .colorManaged(let contract):
        let lut = try library.feature(for: activeLUT, amount: 1)
        features.append(
          .effect(
            ColorManagedLUTFeature(
              lut: lut,
              amount: amount,
              inputColorSpace: contract.inputColorSpace,
              outputColorSpace: contract.outputColorSpace
            )
          )
        )
      }
    }

    features.append(.effect(grain))
    return EditingDocument(mainTree: MainTree(features: features))
  }
}

/// Failures that prevent the editor from freezing its latest authored recipe.
private nonisolated enum EditorRenderRecipeError: LocalizedError, Sendable {
  /// Stabilization is enabled but has not produced source-matched analysis.
  case stabilizationAnalysisNotReady
  /// The selected LUT has stale or unsupported color-space tags.
  case lutColorSpaceContractNotReady(String)

  var errorDescription: String? {
    switch self {
    case .stabilizationAnalysisNotReady:
      return "Stabilization must finish analyzing this video before it can be rendered."
    case .lutColorSpaceContractNotReady(let name):
      return "Set a supported Input and Output for \(name) before rendering it."
    }
  }
}
