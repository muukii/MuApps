//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AVFoundation
import CoreImage
import FargMotionBlur
import FargStabilization
import Foundation

/// The tagged destination used when Färg materializes its final pixels.
///
/// A `.cube` file does not carry a standardized input/output color-space
/// declaration. Färg therefore owns this contract separately from Brightroom's
/// color-cube data. Each declared managed LUT Output is decoded inside the
/// frame feature; this type owns the separate final mastering and encoder
/// contract.
/// A final Unmanaged boundary can instead preserve numeric RGB while still
/// using this type's metadata at the delivery edge.
package nonisolated enum FargVideoOutputColorSpace: Equatable, Sendable {
  case rec709

  package var videoColorInfo: VideoColorInfo {
    switch self {
    case .rec709:
      return .sdrRec709
    }
  }

  /// The mastering space used to interpret the LUT-authored result.
  ///
  /// Keep this separate from the final delivery space so Resolve comparisons
  /// remain grounded in the Rec.709 / Gamma 2.4 mastering intent.
  var lutResultColorSpace: CGColorSpace {
    switch self {
    case .rec709:
      return CGColorSpace(name: CGColorSpace.itur_709)!
    }
  }

  /// The destination space used when final pixels are materialized.
  ///
  /// Core Media's Rec.709 encoding compensates the Gamma 2.4 mastering intent
  /// for Apple's standard 1-1-1 playback while retaining Rec.709 metadata.
  /// Apply this only at the final render destination, never to the LUT input
  /// or to temporal-effect intermediate buffers.
  package var coreMediaDeliveryColorSpace: CGColorSpace {
    switch self {
    case .rec709:
      return CGColorSpace(name: CGColorSpace.coreMedia709)!
    }
  }
}

/// One immutable video-render recipe shared by preview and export.
///
/// The frame feature owns every ordered single-frame effect, including Color
/// Mixer and film grain. Temporal settings live beside it because they
/// require decoded frame neighbors rather than another `ImageEffect`.
package nonisolated struct FargVideoRenderRecipe: Sendable {
  package let frame: FargFrameRenderRecipe
  package let motionBlur: MotionBlurSettings

  /// Clip-specific source analysis and authored stabilization policy.
  ///
  /// The value is absent when Stabilization is disabled. It contains no
  /// decoder, pixel buffer, or VideoToolbox session, so Preview and Export can
  /// safely snapshot and share the exact same source-derived observations.
  package let stabilization: FargVideoStabilizationRecipe?

  package init(
    frame: FargFrameRenderRecipe,
    motionBlur: MotionBlurSettings,
    stabilization: FargVideoStabilizationRecipe? = nil
  ) {
    self.frame = frame
    self.motionBlur = motionBlur
    self.stabilization = stabilization
  }

  /// Resolves concrete output tags without reusing source tags for an authored
  /// or technically normalized result.
  func resolveOutputColorInfo(
    sourceColorInfo: VideoColorInfo
  ) -> VideoColorInfo {
    frame.outputColorSpace?.videoColorInfo
      ?? sourceColorInfo.resolvedForCurrentSDRPipeline
  }
}

/// Immutable Stabilization input carried by one Farg render recipe.
///
/// Analysis is expensive and source-derived, while settings are cheap authored
/// values. Keeping them separate here lets a Strength edit rebuild only the
/// presentation-time-indexed plan without rerunning VideoToolbox analysis.
package nonisolated struct FargVideoStabilizationRecipe: Equatable, Sendable {
  package let analysis: StabilizationAnalysis
  package let settings: StabilizationSettings

  package init(analysis: StabilizationAnalysis, settings: StabilizationSettings) {
    self.analysis = analysis
    self.settings = settings
  }
}

/// Lightweight crop-policy metadata exposed by a prepared render.
package nonisolated struct FargStabilizationPlanSummary: Equatable, Sendable {
  /// Complete authored settings used to build the installed plan.
  package let requestedSettings: StabilizationSettings

  package var requestedStrength: Double {
    requestedSettings.strength
  }

  package let minimumAppliedStrength: Double
  package let isCropLimited: Bool

  package init(_ resolution: StabilizationPlanResolution) {
    self.requestedSettings = resolution.plan.settings
    self.minimumAppliedStrength = resolution.minimumAppliedStrength
    self.isCropLimited = resolution.isCropLimited
  }
}

/// The asset/composition pair a player or asset reader must use together.
nonisolated struct PreparedFargVideoRender: @unchecked Sendable {
  let asset: AVAsset
  let videoComposition: AVVideoComposition
  let outputColorInfo: VideoColorInfo

  /// Requested and crop-limited Strength for the prepared Stabilization plan.
  let stabilizationSummary: FargStabilizationPlanSummary?

  init(
    asset: AVAsset,
    videoComposition: AVVideoComposition,
    outputColorInfo: VideoColorInfo,
    stabilizationSummary: FargStabilizationPlanSummary? = nil
  ) {
    self.asset = asset
    self.videoComposition = videoComposition
    self.outputColorInfo = outputColorInfo
    self.stabilizationSummary = stabilizationSummary
  }
}

/// The temporal-only player stage consumed by Farg's Metal Preview renderer.
///
/// Its pixel buffers are display-oriented and fitted to `previewRenderSize`,
/// but intentionally have not evaluated the frame feature or final delivery
/// transform. Keeping that boundary explicit lets a paused player
/// reuse the cached temporal frame when current-frame controls change.
package nonisolated struct PreparedFargVideoPreviewStage: @unchecked Sendable {
  package let asset: AVAsset
  package let videoComposition: AVVideoComposition
  package let sourceDisplaySize: CGSize
  package let previewRenderSize: CGSize

  /// Requested and crop-limited Strength for the prepared Stabilization plan.
  package let stabilizationSummary: FargStabilizationPlanSummary?
}

/// Controls operational backpressure without changing the authored recipe.
nonisolated enum FargVideoRenderPurpose: Equatable, Sendable {
  /// Realtime playback renders at the fixed orientation-aware 1080p policy.
  case preview
  /// Export completes every requested frame.
  case export

  var allowsRealtimeFrameDropping: Bool {
    switch self {
    case .preview:
      return true
    case .export:
      return false
    }
  }

  func motionBlurRenderTarget(
    sourceDisplaySize: CGSize
  ) throws -> MotionBlurRenderTarget {
    switch self {
    case .preview:
      let target = try FargPreviewRenderTarget(
        sourceDisplaySize: sourceDisplaySize
      )
      return .fitWithin(target.maximumPixelSize)
    case .export:
      return .source
    }
  }
}

/// Prepares the exact rendering path used by both the editor and exporter.
///
/// Stabilization corrects each available temporal input before Motion Blur;
/// the frame feature then changes the blended frame's color response.
package nonisolated struct FargVideoRenderPipeline: Sendable {

  /// Matches Farg's one-percent Strength control without exceeding 1.25× crop.
  package static let stabilizationCropPolicy =
    StabilizationCropPolicy
    .attenuateStrength(step: 0.01)

  private let ciContext: CIContext

  package init(ciContext: CIContext = FargCIContext.shared) {
    self.ciContext = ciContext
  }

  /// Prepares the stable temporal asset used by one editor Preview source.
  ///
  /// The returned source is independent of Preview resolution, LUT state, and
  /// Motion Blur controls. Keeping it alive lets Preview replace only its video
  /// composition while preserving the `AVPlayerItem`, decoder, playhead, and
  /// audio clock.
  package func prepareTemporalPreviewSource(
    asset: AVAsset
  ) async throws -> PreparedMotionBlurSource {
    try await MotionBlurVideoCompositionBuilder(
      quality: .normal,
      ciContext: ciContext,
      allowsRealtimeFrameDropping: true
    )
    .prepareSource(asset: asset)
  }

  /// Builds the temporal-only stage installed upstream of Metal presentation.
  ///
  /// The composition owns orientation, Stabilization, and optional Optical
  /// Flow. It preserves source numeric channels and source tags without
  /// interpreting them, so the downstream current-frame graph can switch
  /// between recorded and analytic camera-Log input while paused.
  package func makeTemporalPreviewStage(
    source: PreparedMotionBlurSource,
    recipe: FargVideoRenderRecipe,
    colorInfo: VideoColorInfo,
    strengthSource: MotionBlurStrengthSource,
    stabilizationResolution: StabilizationPlanResolution? = nil
  ) throws -> PreparedFargVideoPreviewStage {
    strengthSource.update(strength: recipe.motionBlur.strength)
    if recipe.motionBlur.isEnabled == false {
      strengthSource.requestProcessorSessionReset()
    }

    let mode: MotionBlurRenderingMode =
      recipe.motionBlur.isEnabled
      ? .opticalFlow(strength: strengthSource)
      : .currentFrame
    let stabilization = try Self.makeStabilizationPreparation(
      recipe: recipe.stabilization,
      source: source,
      mode: mode,
      precomputedResolution: stabilizationResolution
    )
    let composition = try MotionBlurVideoCompositionBuilder(
      quality: .normal,
      ciContext: ciContext,
      allowsRealtimeFrameDropping: true
    )
    .makeVideoComposition(
      source: source,
      mode: mode,
      renderTarget: try FargVideoRenderPurpose.preview.motionBlurRenderTarget(
        sourceDisplaySize: source.sourceDisplaySize
      ),
      sourceColorManagement: .unmanaged,
      outputColorProperties: colorInfo.motionBlurOutputColorProperties,
      preProcessor: stabilization?.preProcessor,
      postProcessor: { image, renderExtent, _ in
        image.cropped(to: renderExtent)
      }
    )
    return PreparedFargVideoPreviewStage(
      asset: source.asset,
      videoComposition: composition,
      sourceDisplaySize: source.sourceDisplaySize,
      previewRenderSize: composition.renderSize,
      stabilizationSummary: stabilization.map {
        FargStabilizationPlanSummary($0.resolution)
      }
    )
  }

  /// Builds one combined Preview reference over a prepared temporal source.
  ///
  /// Production Live Preview splits `makeTemporalPreviewStage` from the final
  /// Metal renderer. This combined path remains as a pixel-parity reference for
  /// integration tests and diagnostics that need one materialized composition.
  func makeCombinedPreviewRender(
    source: PreparedMotionBlurSource,
    recipe: FargVideoRenderRecipe,
    colorInfo: VideoColorInfo,
    strengthSource: MotionBlurStrengthSource,
    featureSource: FrameFeatureSource,
    stabilizationResolution: StabilizationPlanResolution? = nil
  ) throws -> PreparedFargVideoRender {
    strengthSource.update(strength: recipe.motionBlur.strength)
    if recipe.motionBlur.isEnabled == false {
      strengthSource.requestProcessorSessionReset()
    }
    let outputColorInfo = recipe.resolveOutputColorInfo(
      sourceColorInfo: colorInfo
    )

    let mode: MotionBlurRenderingMode =
      recipe.motionBlur.isEnabled
      ? .opticalFlow(strength: strengthSource)
      : .currentFrame
    let stabilization = try Self.makeStabilizationPreparation(
      recipe: recipe.stabilization,
      source: source,
      mode: mode,
      precomputedResolution: stabilizationResolution
    )
    let composition = try MotionBlurVideoCompositionBuilder(
      quality: .normal,
      ciContext: ciContext,
      allowsRealtimeFrameDropping: true
    )
    .makeVideoComposition(
      source: source,
      mode: mode,
      renderTarget: try FargVideoRenderPurpose.preview.motionBlurRenderTarget(
        sourceDisplaySize: source.sourceDisplaySize
      ),
      sourceColorManagement: recipe.frame.sourceColorManagement,
      outputColorProperties: outputColorInfo.motionBlurOutputColorProperties,
      outputColorSpace:
        recipe.frame.outputColorSpace?.coreMediaDeliveryColorSpace,
      preProcessor: stabilization?.preProcessor,
      postProcessor: Self.makePostProcessor(
        featureSource: featureSource,
        outputColorSpace: recipe.frame.outputColorSpace,
        deliveryMode: recipe.frame.colorGradePipeline.deliveryMode
      )
    )
    return PreparedFargVideoRender(
      asset: source.asset,
      videoComposition: composition,
      outputColorInfo: outputColorInfo,
      stabilizationSummary: stabilization.map {
        FargStabilizationPlanSummary($0.resolution)
      }
    )
  }

  func prepare(
    asset: AVAsset,
    recipe: FargVideoRenderRecipe,
    colorInfo: VideoColorInfo,
    purpose: FargVideoRenderPurpose
  ) async throws -> PreparedFargVideoRender {
    let outputColorInfo = recipe.resolveOutputColorInfo(
      sourceColorInfo: colorInfo
    )
    let builder = MotionBlurVideoCompositionBuilder(
      quality: .normal,
      ciContext: ciContext,
      allowsRealtimeFrameDropping: purpose.allowsRealtimeFrameDropping
    )
    let source = try await builder.prepareSource(asset: asset)
    let mode: MotionBlurRenderingMode =
      recipe.motionBlur.isEnabled
      ? .opticalFlow(
        strength: MotionBlurStrengthSource(
          strength: recipe.motionBlur.strength
        )
      )
      : .currentFrame
    let stabilization = try Self.makeStabilizationPreparation(
      recipe: recipe.stabilization,
      source: source,
      mode: mode
    )
    let composition = try builder.makeVideoComposition(
      source: source,
      mode: mode,
      renderTarget: try purpose.motionBlurRenderTarget(
        sourceDisplaySize: source.sourceDisplaySize
      ),
      sourceColorManagement: recipe.frame.sourceColorManagement,
      outputColorProperties: outputColorInfo.motionBlurOutputColorProperties,
      outputColorSpace:
        recipe.frame.outputColorSpace?.coreMediaDeliveryColorSpace,
      preProcessor: stabilization?.preProcessor,
      postProcessor: Self.makePostProcessor(
        featureSource: FrameFeatureSource(feature: recipe.frame.feature),
        outputColorSpace: recipe.frame.outputColorSpace,
        deliveryMode: recipe.frame.colorGradePipeline.deliveryMode
      )
    )
    return PreparedFargVideoRender(
      asset: source.asset,
      videoComposition: composition,
      outputColorInfo: outputColorInfo,
      stabilizationSummary: stabilization.map {
        FargStabilizationPlanSummary($0.resolution)
      }
    )
  }

  /// Builds the source-timeline plan consumed before temporal blending.
  ///
  /// Current-frame mode uses every authored analysis PTS. Optical Flow instead
  /// requests a fixed cadence, so all of those exact source times participate
  /// in the planner's segment-wide crop proof.
  package static func makeStabilizationResolution(
    recipe: FargVideoStabilizationRecipe,
    source: PreparedMotionBlurSource,
    mode: MotionBlurRenderingMode
  ) throws -> StabilizationPlanResolution {
    guard
      recipe.analysis.timeRange.start == source.sourceTimeRange.start,
      recipe.analysis.timeRange.duration == source.sourceTimeRange.duration
    else {
      throw FargVideoRenderPipelineError.stabilizationSourceTimelineMismatch(
        analysis: recipe.analysis.timeRange,
        source: source.sourceTimeRange
      )
    }

    let renderTimes: [CMTime]
    switch mode {
    case .currentFrame:
      renderTimes = recipe.analysis.observations.map(\.presentationTime)
    case .opticalFlow:
      renderTimes = try fixedCadenceSourceTimes(
        timeRange: source.sourceTimeRange,
        frameDuration: source.frameDuration
      )
    }
    return try StabilizationPlanner().makeResolvedPlan(
      from: recipe.analysis,
      settings: recipe.settings,
      renderTimes: renderTimes,
      cropPolicy: stabilizationCropPolicy
    )
  }

  /// Enumerates the source PTS represented by Optical Flow's zero-based grid.
  static func fixedCadenceSourceTimes(
    timeRange: CMTimeRange,
    frameDuration: CMTime
  ) throws -> [CMTime] {
    guard
      timeRange.isValid,
      timeRange.start.isNumeric,
      timeRange.duration.isNumeric,
      timeRange.duration > .zero,
      frameDuration.isNumeric,
      frameDuration > .zero
    else {
      throw FargVideoRenderPipelineError.invalidStabilizationCadence
    }

    var result: [CMTime] = []
    var compositionTime = CMTime.zero
    while compositionTime < timeRange.duration {
      result.append(timeRange.start + compositionTime)
      let nextTime = compositionTime + frameDuration
      guard nextTime > compositionTime else {
        throw FargVideoRenderPipelineError.invalidStabilizationCadence
      }
      compositionTime = nextTime
    }
    return result
  }

  private struct StabilizationPreparation {
    let preProcessor: MotionBlurVideoCompositionBuilder.PreProcessor?
    let resolution: StabilizationPlanResolution
  }

  private static func makeStabilizationPreparation(
    recipe: FargVideoStabilizationRecipe?,
    source: PreparedMotionBlurSource,
    mode: MotionBlurRenderingMode,
    precomputedResolution: StabilizationPlanResolution? = nil
  ) throws -> StabilizationPreparation? {
    guard let recipe else {
      precondition(
        precomputedResolution == nil,
        "A Stabilization resolution requires a Stabilization recipe."
      )
      return nil
    }
    let resolution: StabilizationPlanResolution
    if let precomputedResolution {
      precondition(
        precomputedResolution.plan.settings == recipe.settings
          && precomputedResolution.plan.timeRange == recipe.analysis.timeRange
          && precomputedResolution.plan.sourceDisplaySize
            == recipe.analysis.sourceDisplaySize,
        "The Stabilization resolution must match the current recipe and analysis."
      )
      resolution = precomputedResolution
    } else {
      resolution = try makeStabilizationResolution(
        recipe: recipe,
        source: source,
        mode: mode
      )
    }
    // Strength zero is the module's exact bypass contract. Omitting the hook
    // also preserves Motion Blur's direct-buffer path and avoids a geometry-
    // only Core Image materialization changing otherwise untouched pixels.
    guard recipe.settings.strength > 0 else {
      return StabilizationPreparation(
        preProcessor: nil,
        resolution: resolution
      )
    }
    let plan = resolution.plan
    let preProcessor: MotionBlurVideoCompositionBuilder.PreProcessor = {
      image,
      renderExtent,
      sourcePresentationTime in
      try StabilizationRenderTransform.apply(
        plan,
        at: sourcePresentationTime,
        to: image,
        renderExtent: renderExtent
      )
    }
    return StabilizationPreparation(
      preProcessor: preProcessor,
      resolution: resolution
    )
  }

  /// Builds the shared frame post-processor for the complete frame feature.
  ///
  /// Motion blur has already run before this closure. The frame feature then
  /// evaluates its ordered single-frame members, including the fixed grade,
  /// Color Mixer, and film grain, using the composition time supplied for this
  /// frame. Unmanaged delivery is prepared only after those authored effects,
  /// so none of them receives an inferred LUT-output color space.
  private static func makePostProcessor(
    featureSource: FrameFeatureSource,
    outputColorSpace: FargVideoOutputColorSpace?,
    deliveryMode: ColorGradePipelineDeliveryMode
  ) -> MotionBlurVideoCompositionBuilder.PostProcessor {
    let renderer = FargFrameRenderer(
      outputColorSpace: outputColorSpace?.coreMediaDeliveryColorSpace,
      deliveryMode: deliveryMode
    )
    return { image, renderExtent, compositionTime in
      try renderer.render(
        image,
        feature: featureSource.snapshot(),
        extent: renderExtent,
        time: compositionTime
      )
    }
  }
}

/// Failures combining source-derived analysis with a prepared render source.
nonisolated enum FargVideoRenderPipelineError: LocalizedError, Equatable, Sendable {
  /// The analysis belongs to a different source timeline than the recipe asset.
  case stabilizationSourceTimelineMismatch(
    analysis: CMTimeRange,
    source: CMTimeRange
  )

  /// Optical Flow supplied an invalid or non-advancing fixed cadence.
  case invalidStabilizationCadence

  var errorDescription: String? {
    switch self {
    case .stabilizationSourceTimelineMismatch:
      return "Stabilization analysis does not belong to this video's timeline."
    case .invalidStabilizationCadence:
      return "Couldn't resolve the Stabilization render cadence."
    }
  }
}
