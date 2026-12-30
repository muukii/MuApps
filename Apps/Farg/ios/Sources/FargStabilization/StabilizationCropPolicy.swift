//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// Selects how plan construction responds when authored correction exceeds the crop limit.
public enum StabilizationCropPolicy: Equatable, Sendable {

  /// Largest bounded search accepted by `attenuateStrength`, including zero.
  ///
  /// This permits correction resolution down to 0.01% across the complete
  /// Strength range while preventing an accidentally tiny step from creating
  /// an effectively unbounded synchronous search.
  public static let maximumAttenuationCandidateCount = 10_001

  /// Preserves the authored Strength exactly and fails when it cannot fit.
  case strict

  /// Reduces Strength independently for each camera-path segment until it fits.
  ///
  /// Candidate strengths descend from the authored value by `step`, including
  /// zero as the final candidate. The first candidate whose complete segment
  /// passes the exact crop proof is selected. A caller can therefore choose a
  /// resolution matching its authored control without relying on crop
  /// feasibility being monotonic with Strength.
  ///
  /// The complete search, including the requested and exact-zero candidates,
  /// must not exceed `maximumAttenuationCandidateCount`.
  case attenuateStrength(step: Double)
}

/// The selected Strength and crop for one continuous camera-path segment.
public struct StabilizationPlanSegmentResolution: Equatable, Sendable {

  /// Zero-based camera-path segment represented by this result.
  public let pathSegmentIndex: Int

  /// Clip-authored Strength requested for this segment.
  public let requestedStrength: Double

  /// Strength proved renderable for every supplied time in this segment.
  public let appliedStrength: Double

  /// Uniform crop scale shared by every frame in this segment.
  public let cropScale: Double

  /// Whether crop policy reduced the authored Strength.
  public var isCropLimited: Bool {
    appliedStrength < requestedStrength
  }

  init(
    pathSegmentIndex: Int,
    requestedStrength: Double,
    appliedStrength: Double,
    cropScale: Double
  ) {
    self.pathSegmentIndex = pathSegmentIndex
    self.requestedStrength = requestedStrength
    self.appliedStrength = appliedStrength
    self.cropScale = cropScale
  }
}

/// A renderable plan together with truthful crop-policy metadata.
public struct StabilizationPlanResolution: Equatable, Sendable {

  /// The immutable plan consumed by Preview or Export.
  public let plan: StabilizationPlan

  /// Crop behavior used while resolving the plan.
  public let cropPolicy: StabilizationCropPolicy

  /// Clip-authored Strength supplied to the planner.
  public let requestedStrength: Double

  /// Applied Strength and crop selected for each camera-path segment.
  public let segments: [StabilizationPlanSegmentResolution]

  /// Whether any segment required less than the authored Strength.
  public var isCropLimited: Bool {
    segments.contains(where: \.isCropLimited)
  }

  /// The least Strength applied by any segment.
  ///
  /// A valid stabilization plan always contains at least one segment. The
  /// authored value remains a defensive fallback for an empty internal result.
  public var minimumAppliedStrength: Double {
    segments.map(\.appliedStrength).min() ?? requestedStrength
  }

  init(
    plan: StabilizationPlan,
    cropPolicy: StabilizationCropPolicy,
    requestedStrength: Double,
    segments: [StabilizationPlanSegmentResolution]
  ) {
    self.plan = plan
    self.cropPolicy = cropPolicy
    self.requestedStrength = requestedStrength
    self.segments = segments
  }
}

/// Invalid authored values supplied to adaptive crop resolution.
public enum StabilizationPlanResolutionError: LocalizedError, Equatable, Sendable {
  /// The decrement must be finite, greater than zero, no greater than one, and
  /// produce no more than the documented maximum candidate count.
  case invalidStrengthStep(Double)

  public var errorDescription: String? {
    switch self {
    case .invalidStrengthStep(let step):
      return
        "Stabilization Strength attenuation requires a finite step greater than zero "
        + "and no greater than one, with no more than "
        + "\(StabilizationCropPolicy.maximumAttenuationCandidateCount) candidates "
        + "(received \(step))."
    }
  }
}
