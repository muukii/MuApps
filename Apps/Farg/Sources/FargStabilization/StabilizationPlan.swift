//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreMedia
import Foundation

/// The spatial correction evaluated for one presentation time.
public struct StabilizationPlanSample: Equatable, Sendable {

  /// The exact source or render time represented by this sample.
  public let presentationTime: CMTime

  /// Maps centered isotropic source coordinates into stabilized output coordinates.
  public let sourceToOutputTransform: StabilizationSimilarityTransform

  /// Constant path-segment zoom included in `sourceToOutputTransform`.
  public let cropScale: Double

  /// Confidence inherited from the surrounding global-motion observations.
  public let confidence: Double

  /// Zero-based camera-path segment that owns this sample.
  public let pathSegmentIndex: Int
}

/// An immutable, presentation-time-indexed stabilization result.
///
/// The plan contains no asset, decoder, pixel buffer, or VideoToolbox session.
/// Supplying all times a compositor may request to `StabilizationPlanner`
/// produces one constant crop scale per path segment. For nonzero Strength, the crop
/// reserves the source-pixel margin in
/// `StabilizationSettings.samplingSafetyInsetPixels`; its no-black-border
/// guarantee therefore assumes the renderer uses a reconstruction filter
/// footprint no wider than that margin. A Strength value of zero is an exact
/// bypass with no crop-coverage proof. Querying another interpolated time
/// remains safe: the lookup either proves that scale covers the output or throws
/// `StabilizationError.cropLimitExceeded`.
public struct StabilizationPlan: Equatable, Sendable {

  /// Display geometry used to interpret the normalized transforms.
  public let sourceDisplaySize: CGSize

  /// The source timeline covered by the plan.
  public let timeRange: CMTimeRange

  /// Authored settings from which this plan was derived.
  ///
  /// A plan returned through `StabilizationPlanResolution` retains the requested
  /// Strength here. Consult its segment metadata for any crop-limited Strength
  /// selected by an adaptive policy.
  public let settings: StabilizationSettings

  /// Stabilized values at every analyzed source observation.
  public let samples: [StabilizationPlanSample]

  let keyframes: [StabilizationPlanKeyframe]
  let outputBounds: CGRect
  let safeSourceBounds: CGRect

  init(
    sourceDisplaySize: CGSize,
    timeRange: CMTimeRange,
    settings: StabilizationSettings,
    keyframes: [StabilizationPlanKeyframe],
    outputBounds: CGRect,
    safeSourceBounds: CGRect
  ) throws {
    self.sourceDisplaySize = sourceDisplaySize
    self.timeRange = timeRange
    self.settings = settings
    self.keyframes = keyframes
    self.outputBounds = outputBounds
    self.safeSourceBounds = safeSourceBounds
    self.samples = try keyframes.map { keyframe in
      try Self.makeSample(
        presentationTime: keyframe.presentationTime,
        unzoomedTransform: keyframe.unzoomedTransform,
        cropScale: keyframe.cropScale,
        confidence: keyframe.confidence,
        pathSegmentIndex: keyframe.pathSegmentIndex,
        outputBounds: outputBounds,
        safeSourceBounds: safeSourceBounds,
        maximumScale: settings.maximumAutomaticScale
      )
    }
  }

  /// Evaluates the plan at an arbitrary source presentation time.
  ///
  /// Transforms interpolate only within one camera-path segment. A time in the
  /// gap before a new boundary retains the preceding segment rather than
  /// blending unrelated camera paths.
  public func sample(
    at presentationTime: CMTime
  ) throws -> StabilizationPlanSample {
    guard presentationTime.isNumeric else {
      throw StabilizationError.invalidPresentationTime(presentationTime)
    }
    guard timeRange.containsTime(presentationTime) else {
      throw StabilizationError.requestedTimeOutsideTimeRange(
        presentationTime: presentationTime,
        timeRange: timeRange
      )
    }
    guard let first = keyframes.first, let last = keyframes.last else {
      throw StabilizationError.missingObservations
    }
    if presentationTime <= first.presentationTime {
      return samples[0]
    }
    if presentationTime >= last.presentationTime {
      return samples[samples.count - 1]
    }

    var lowerIndex = 0
    var upperIndex = keyframes.count - 1
    while lowerIndex + 1 < upperIndex {
      let middleIndex = (lowerIndex + upperIndex) / 2
      if keyframes[middleIndex].presentationTime <= presentationTime {
        lowerIndex = middleIndex
      } else {
        upperIndex = middleIndex
      }
    }

    let lower = keyframes[lowerIndex]
    let upper = keyframes[upperIndex]
    if presentationTime == lower.presentationTime {
      return samples[lowerIndex]
    }
    if presentationTime == upper.presentationTime {
      return samples[upperIndex]
    }
    guard lower.pathSegmentIndex == upper.pathSegmentIndex else {
      return samples[lowerIndex]
    }

    let interval = upper.presentationTime - lower.presentationTime
    let elapsed = presentationTime - lower.presentationTime
    let progress = elapsed.seconds / interval.seconds
    let unzoomedTransform = try lower.unzoomedTransform.interpolated(
      to: upper.unzoomedTransform,
      progress: progress
    )
    let confidence =
      lower.confidence * (1 - progress)
      + upper.confidence * progress
    return try Self.makeSample(
      presentationTime: presentationTime,
      unzoomedTransform: unzoomedTransform,
      cropScale: lower.cropScale,
      confidence: confidence,
      pathSegmentIndex: lower.pathSegmentIndex,
      outputBounds: outputBounds,
      safeSourceBounds: safeSourceBounds,
      maximumScale: settings.maximumAutomaticScale
    )
  }

  private static func makeSample(
    presentationTime: CMTime,
    unzoomedTransform: StabilizationSimilarityTransform,
    cropScale: Double,
    confidence: Double,
    pathSegmentIndex: Int,
    outputBounds: CGRect,
    safeSourceBounds: CGRect,
    maximumScale: Double
  ) throws -> StabilizationPlanSample {
    guard
      StabilizationCropPlanner.isScale(
        cropScale,
        validFor: unzoomedTransform,
        outputBounds: outputBounds,
        safeSourceBounds: safeSourceBounds
      )
    else {
      throw StabilizationError.cropLimitExceeded(
        presentationTime: presentationTime,
        maximumScale: maximumScale
      )
    }
    let cropTransform = try StabilizationSimilarityTransform(scale: cropScale)
    return StabilizationPlanSample(
      presentationTime: presentationTime,
      sourceToOutputTransform: try unzoomedTransform.followed(
        by: cropTransform
      ),
      cropScale: cropScale,
      confidence: confidence,
      pathSegmentIndex: pathSegmentIndex
    )
  }
}

struct StabilizationPlanKeyframe: Equatable, Sendable {
  let presentationTime: CMTime
  let unzoomedTransform: StabilizationSimilarityTransform
  let cropScale: Double
  let confidence: Double
  let pathSegmentIndex: Int
}
