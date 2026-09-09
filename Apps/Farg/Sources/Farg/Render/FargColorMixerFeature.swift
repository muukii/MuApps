//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import CoreImage

/// Farg-owned Color Mixer evaluated after Tone Curve and before the fixed grade.
nonisolated struct FargColorMixerFeature: ImageEffectFeatureType {
  /// Stable identity of the single Color Mixer node in an editing document.
  let id: FeatureID

  /// The complete authored eight-band adjustment.
  let adjustment: ColorMixerAdjustment

  /// Whether the feature requires a Metal pass.
  let isEnabled: Bool

  private let renderPlan: ColorMixerRenderPlan?

  init(
    id: FeatureID = FeatureID(rawValue: "farg.color-mixer"),
    adjustment: ColorMixerAdjustment
  ) {
    self.id = id
    self.adjustment = adjustment
    renderPlan = ColorMixerRenderPlan(adjustment: adjustment)
    isEnabled = renderPlan != nil
  }

  /// Evaluates one pass, preserving the exact neutral bypass.
  func apply(to image: CIImage, context: FeatureEvaluationContext) throws -> CIImage {
    guard let renderPlan else { return image }
    return try ColorMixerRenderer.apply(to: image, plan: renderPlan)
  }

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.id == rhs.id && lhs.renderPlan == rhs.renderPlan
  }
}
