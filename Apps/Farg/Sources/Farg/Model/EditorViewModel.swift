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
  /// Per-clip LUT Input profiles change how this LUT is evaluated, but never
  /// change its availability or authored selection.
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
      library.lut(id: id)?.id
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

  /// Clears a selection whose LUT was removed by a library revision.
  func reconcileSelectedLUT() {
    if let selectedLUTID, library.lut(id: selectedLUTID) == nil {
      self.selectedLUTID = nil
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
    let profile = resolvedClip?.lutInputColorProfile ?? .asRecorded
    let activeLUT =
      selectedLUTID
      .flatMap(library.lut(id:))
      .flatMap { amount > Self.minimumAmount ? $0 : nil }
    let usesInputColorTransform =
      profile.hasAnalyticTransform && activeLUT != nil
    return FargVideoRenderRecipe(
      document: try makeDocument(
        profile: profile,
        activeLUT: activeLUT
      ),
      motionBlur: motionBlur,
      stabilization: try makeStabilizationRecipe(
        for: resolvedClip,
        requiresReadyAnalysis: requiresReadyStabilization
      ),
      lutOutputColorSpace: activeLUT == nil ? nil : .rec709,
      lutInputColorProfile: profile,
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
  /// An analytic profile decodes before the shared linear adjustments and
  /// converts to DaVinci Wide Gamut / Intermediate only inside the selected
  /// LUT stage. Without a LUT, the profile is intentionally inert because the
  /// app has no implicit DWG/Intermediate display transform or delivery tag.
  private func makeDocument(
    profile: LUTInputColorProfile,
    activeLUT: LUT?
  ) throws -> EditingDocument {
    var features: [MainFeature] = []
    if profile.hasAnalyticTransform, activeLUT != nil {
      features.append(.effect(CameraLogDecodeFeature(profile: profile)))
    }
    features.append(.effect(whiteBalance.feature))
    features.append(.effect(exposure.feature))
    features.append(.effect(FargToneCurveFeature(value: toneCurve)))

    if let activeLUT {
      let lut = try library.feature(for: activeLUT, amount: 1)
      if profile.hasAnalyticTransform {
        features.append(
          .effect(
            DaVinciIntermediateLUTFeature(lut: lut, amount: amount)
          )
        )
      } else {
        features.append(.effect(try library.feature(for: activeLUT, amount: amount)))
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

  var errorDescription: String? {
    switch self {
    case .stabilizationAnalysisNotReady:
      return "Stabilization must finish analyzing this video before it can be rendered."
    }
  }
}
