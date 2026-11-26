//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import BrightroomUI

/// A global adjustment parameter that the inspector's controls edit.
///
/// The inspector lists the items of its `AdjustmentSection`s. Color Grading and
/// Grain have their own controls. Other parameters map a -100...100 (or 0...100
/// for zero-based ranges) slider value onto the corresponding member of the
/// feature: a member of `ImageEditorFeature.Effects`, evaluated before the
/// painted blur and the final crop, or `ImageEditorFeature.vignette`, evaluated
/// after the crop.
enum Adjustment: CaseIterable {
  case exposure
  case contrast
  case highlights
  case shadows
  case whites
  case blacks
  case warmth
  case tint
  case vibrance
  case saturation
  case colorGrading
  case texture
  case clarity
  case dehaze
  case vignette
  case grain

  var accessibilityIdentifier: String {
    "image-editor.adjust.\(String(describing: self))"
  }

  /// Zero-based parameters only strengthen in one direction.
  private var isZeroBased: Bool {
    switch self {
    case .highlights, .vignette:
      return true
    case .exposure, .contrast, .shadows, .whites, .blacks, .warmth, .tint, .vibrance, .saturation,
      .colorGrading, .texture, .clarity, .dehaze, .grain:
      return false
    }
  }

  var sliderRange: ClosedRange<Double>? {
    switch self {
    case .colorGrading, .grain:
      return nil
    case .exposure, .contrast, .highlights, .shadows, .whites, .blacks, .warmth, .tint, .vibrance,
      .saturation, .texture, .clarity, .dehaze, .vignette:
      return isZeroBased ? 0...100 : -100...100
    }
  }

  /// The maximum effect value the slider's positive end maps to.
  ///
  /// The parameters Brightroom 5 had mirror its slider maxima; Whites, Blacks,
  /// Tint, Vibrance, Texture, Clarity and Dehaze map one to one, so Blacks
  /// keeps `BlacksFeature`'s sign: a positive value lifts the blacks, as in
  /// Lightroom. Most parametric features carry unbounded values, so the
  /// slider scale is the editor's policy.
  private var maximumFilterValue: Double {
    switch self {
    case .colorGrading, .grain: return 0
    case .exposure: return 1.8
    case .contrast: return 0.18
    case .highlights: return 1
    case .shadows: return 1
    case .warmth: return 3000
    case .saturation: return 1
    case .vignette: return 2
    case .whites, .blacks, .tint, .vibrance, .texture, .clarity, .dehaze: return 100
    }
  }

  /// The current slider value for this parameter.
  func sliderValue(in feature: ImageEditorFeature) -> Double {
    let effects = feature.effects
    let filterValue: Double
    switch self {
    case .colorGrading, .grain:
      return 0
    case .exposure:
      filterValue = effects.exposure?.ev ?? 0
    case .contrast:
      filterValue = effects.contrast?.value ?? 0
    case .highlights:
      filterValue = effects.highlights?.value ?? 0
    case .shadows:
      filterValue = effects.shadows?.value ?? 0
    case .whites:
      filterValue = effects.whites?.amount ?? 0
    case .blacks:
      filterValue = effects.blacks?.amount ?? 0
    case .warmth:
      filterValue = effects.whiteBalance?.temperature ?? 0
    case .tint:
      filterValue = effects.whiteBalance?.tint ?? 0
    case .vibrance:
      filterValue = effects.vibrance?.amount ?? 0
    case .saturation:
      filterValue = effects.saturation?.value ?? 0
    case .texture:
      filterValue = effects.texture?.amount ?? 0
    case .clarity:
      filterValue = effects.clarity?.amount ?? 0
    case .dehaze:
      filterValue = effects.dehaze?.amount ?? 0
    case .vignette:
      filterValue = feature.vignette?.value ?? 0
    }

    guard maximumFilterValue != 0 else {
      return 0
    }

    return (filterValue / maximumFilterValue * 100).rounded()
  }

  /// Writes a slider value into the feature.
  ///
  /// An existing effect is updated in place, so its parameters the slider
  /// does not control are kept. A neutral value removes the effect, including
  /// those parameters, so untouched parameters stay absent, except white
  /// balance, removed only when temperature and tint are both neutral.
  func apply(sliderValue: Double, to feature: inout ImageEditorFeature) {
    guard let sliderRange else { return }
    let clamped = min(
      max(sliderValue, sliderRange.lowerBound),
      sliderRange.upperBound
    )
    let filterValue = clamped / 100 * maximumFilterValue
    let value: Double? = abs(clamped) < 0.5 ? nil : filterValue

    switch self {
    case .colorGrading, .grain:
      return
    case .exposure:
      Self.upsert(
        value,
        into: &feature.effects.exposure,
        make: { ExposureFeature(ev: $0) },
        update: { $0.ev = $1 }
      )
    case .contrast:
      Self.upsert(
        value,
        into: &feature.effects.contrast,
        make: { ContrastFeature(value: $0) },
        update: { $0.value = $1 }
      )
    case .highlights:
      Self.upsert(
        value,
        into: &feature.effects.highlights,
        make: { HighlightsFeature(value: $0) },
        update: { $0.value = $1 }
      )
    case .shadows:
      Self.upsert(
        value,
        into: &feature.effects.shadows,
        make: { ShadowsFeature(value: $0) },
        update: { $0.value = $1 }
      )
    case .whites:
      Self.upsert(
        value,
        into: &feature.effects.whites,
        make: { WhitesFeature(amount: $0) },
        update: { $0.amount = $1 }
      )
    case .blacks:
      Self.upsert(
        value,
        into: &feature.effects.blacks,
        make: { BlacksFeature(amount: $0) },
        update: { $0.amount = $1 }
      )
    case .warmth, .tint:
      var balance = feature.effects.whiteBalance ?? WhiteBalanceFeature(temperature: 0)
      if self == .warmth {
        balance.temperature = value ?? 0
      } else {
        balance.tint = value ?? 0
      }
      if balance.temperature == 0, balance.tint == 0 {
        feature.effects.whiteBalance = nil
      } else {
        feature.effects.whiteBalance = balance
      }
    case .vibrance:
      Self.upsert(
        value,
        into: &feature.effects.vibrance,
        make: { VibranceFeature(amount: $0) },
        update: { $0.amount = $1 }
      )
    case .saturation:
      Self.upsert(
        value,
        into: &feature.effects.saturation,
        make: { SaturationFeature(value: $0) },
        update: { $0.value = $1 }
      )
    case .texture:
      Self.upsert(
        value,
        into: &feature.effects.texture,
        make: { TextureFeature(amount: $0) },
        update: { $0.amount = $1 }
      )
    case .clarity:
      Self.upsert(
        value,
        into: &feature.effects.clarity,
        make: { ClarityFeature(amount: $0) },
        update: { $0.amount = $1 }
      )
    case .dehaze:
      Self.upsert(
        value,
        into: &feature.effects.dehaze,
        make: { DehazeFeature(amount: $0) },
        update: { $0.amount = $1 }
      )
    case .vignette:
      Self.upsert(
        value,
        into: &feature.vignette,
        make: { VignetteFeature(value: $0) },
        update: { $0.value = $1 }
      )
    }
  }

  /// Updates an existing effect in place (keeping the parameters the slider
  /// does not control), creates a missing one, or removes it when the slider
  /// returns to neutral.
  private static func upsert<Member>(
    _ value: Double?,
    into member: inout Member?,
    make: (Double) -> Member,
    update: (inout Member, Double) -> Void
  ) {
    guard let value else {
      member = nil
      return
    }

    if var existing = member {
      update(&existing, value)
      member = existing
    } else {
      member = make(value)
    }
  }
}
