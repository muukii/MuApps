//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import CoreImage
import Synchronization
import ToneCurveCore

/// Färg-owned parametric Tone Curve effect.
///
/// Constructing the feature resolves an immutable render plan once. Frame
/// evaluation then reuses that plan and its cached Core Image table.
nonisolated struct FargToneCurveFeature: ImageEffectFeatureType {

  /// Stable identity of the document feature node.
  let id: FeatureID

  /// The four normalized curves authored by the shared editor.
  let value: ToneCurveEditorValue

  /// Whether at least one channel changes the mathematical identity mapping.
  let isEnabled: Bool

  private let renderPlan: ToneCurveRenderPlan?

  /// Creates a feature and resolves its sampled render plan exactly once.
  init(
    id: FeatureID = FeatureID(rawValue: "farg.tone-curve"),
    value: ToneCurveEditorValue
  ) {
    let renderPlan = FargToneCurveRenderPlanCache.shared.plan(for: value)
    self.id = id
    self.value = value
    self.isEnabled = renderPlan != nil
    self.renderPlan = renderPlan
  }

  /// Evaluates the precompiled plan while preserving a neutral exact bypass.
  func apply(
    to image: CIImage,
    context: FeatureEvaluationContext
  ) throws -> CIImage {
    guard let renderPlan else { return image }
    return try ToneCurveRenderer.apply(to: image, plan: renderPlan)
  }

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.id == rhs.id
      && lhs.isEnabled == rhs.isEnabled
      && lhs.renderPlan?.identity == rhs.renderPlan?.identity
  }
}

/// Shares the latest compiled curve between Preview, Export, and LUT stills.
///
/// Interactive editing normally advances one value at a time. A one-entry
/// cache prevents every visible LUT cell from rebuilding the same four 4,096
/// sample tables while keeping memory bounded as authored coordinates change.
private nonisolated final class FargToneCurveRenderPlanCache: Sendable {

  struct Entry: Sendable {
    let identity: ToneCurveRenderIdentity
    let plan: ToneCurveRenderPlan
  }

  static let shared = FargToneCurveRenderPlanCache()

  private let storage = Mutex<Entry?>(nil)

  func plan(for value: ToneCurveEditorValue) -> ToneCurveRenderPlan? {
    guard let identity = ToneCurveRenderIdentity(activeValue: value) else {
      return nil
    }

    return storage.withLock { entry in
      if let entry, entry.identity == identity {
        return entry.plan
      }
      guard let plan = ToneCurveRenderPlan(value: value) else { return nil }
      entry = Entry(identity: identity, plan: plan)
      return plan
    }
  }
}
