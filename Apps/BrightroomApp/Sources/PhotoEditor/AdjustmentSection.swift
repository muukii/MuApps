//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import Foundation

/// A group of adjustments the inspector shows as one card with one switch,
/// as Lightroom's Edit panel groups them: its panels, their controls' English
/// names and their order. `allCases` is the card order.
///
/// Each section owns a fixed set of the feature's members: its card shows
/// them, its switch removes and restores them, and its reset removes them.
/// Light also owns the exposure of a RAW photo's development, which its
/// Exposure row edits there (`PhotoEdit`); the functions over an edit include
/// it, and those over a feature cover the feature's members only.
/// No section owns `effects.preset`, `brightness`, `sharpen`, `unsharpMask`,
/// `gaussianBlur`, `fade` or `custom`, the painted blur, the crop or the
/// development's white balance; the inspector's Reset also removes
/// `brightness` and `gaussianBlur` and returns the development to the
/// shooting settings (`clearingAll(in:)`). When Brightroom adds a member to
/// `ImageEditorFeature.Effects`, give it a section (an `Adjustment`, an item
/// in `items` and a line in `copyMembers(from:to:)`) or add it to the kept
/// list of `AdjustmentSectionTests`, which fails until one of them holds.
enum AdjustmentSection: CaseIterable, Identifiable, Hashable, Sendable {

  /// Exposure and tone, as Lightroom's Light panel.
  case light
  /// White balance, color intensity and color grading, as Lightroom's Color
  /// panel.
  case color
  /// Texture, clarity, haze, vignette and grain, as Lightroom's Effects
  /// panel.
  case effects

  /// The bar a slider draws behind its knob.
  enum Track: Hashable, Sendable {
    /// A bar filled from the neutral value to the knob.
    case plain
    /// Blue through gray to yellow.
    case temperature
    /// Green through gray to pink.
    case tint
  }

  /// How a slider's value reads.
  enum Unit: Hashable, Sendable {
    case percent
    case number
    /// An angle in degrees, to a tenth: the crop panel's Straighten.
    case degrees

    /// The digits after the point of a value in this unit, which the slider
    /// reports and the inspector shows.
    var fractionDigits: Int {
      switch self {
      case .percent, .number:
        0
      case .degrees:
        1
      }
    }
  }

  /// A slider that edits one parameter over its `sliderRange`, through
  /// `Adjustment.apply(sliderValue:to:)`. Its neutral value is zero.
  struct Row: Identifiable, Hashable {

    let parameter: Adjustment
    let title: String
    let track: Track
    let unit: Unit

    var id: Adjustment { parameter }
  }

  /// One part of a section's card, in the card's order.
  enum Item: Hashable {
    /// White balance's row (`whiteBalanceTitle`) with the White Balance
    /// Selector, the eyedropper that starts the gray point.
    case grayPoint
    /// A slider that edits one parameter.
    case slider(Row)
    /// The Color Grading group (`colorGradingTitle`), which expands and
    /// collapses within its card: the grading wheels and `gradingAxes`.
    case colorGrading
    /// Grain, then its Size and Roughness: one slider per `grainAxes` entry.
    case grain
  }

  /// A slider that edits one value of a member, such as the grain size.
  struct Axis<Value>: Identifiable {

    let id: String
    let title: String
    let keyPath: WritableKeyPath<Value, Double>
    let range: ClosedRange<Double>
    let neutralValue: Double
    let unit: Unit
    let track: Track
  }

  /// A section's switch: on while the feature has values in the section, off
  /// while it has none but kept ones (`Switches`).
  enum SwitchState: Equatable, Sendable {
    case on
    case off
  }

  var id: Self { self }

  var title: String {
    switch self {
    case .light:
      return String(localized: "Light", bundle: #bundle, comment: "The title of the inspector's card of exposure and tone adjustments, as Lightroom's Light panel.")
    case .color:
      return String(localized: "Color", bundle: #bundle, comment: "The title of the inspector's card of white balance, color intensity and color grading, as Lightroom's Color panel.")
    case .effects:
      return String(localized: "Effects", bundle: #bundle, comment: "The title of the inspector's card of texture, clarity, dehaze, vignette and grain, as Lightroom's Effects panel.")
    }
  }

  /// The title of the Color card's white balance row, which holds the White
  /// Balance Selector.
  static var whiteBalanceTitle: String {
    String(localized: "White Balance", bundle: #bundle, comment: "The title of the inspector's row of the White Balance Selector, above the Temp and Tint sliders, as in Lightroom's Color panel.")
  }

  /// The title of the Color card's Color Grading group, and the name of its
  /// layout picker.
  static var colorGradingTitle: String {
    String(localized: "Color Grading", bundle: #bundle, comment: "The group of color grading wheels in the inspector's Color card, which expands and collapses, and the name of its layout picker.")
  }

  /// What the section's card holds, in order.
  var items: [Item] {
    switch self {
    case .light:
      return [
        .slider(
          Row(
            parameter: .exposure,
            title: String(localized: "Exposure", bundle: #bundle, comment: "The inspector's slider of the photo's exposure."),
            track: .plain,
            unit: .percent
          )
        ),
        .slider(
          Row(
            parameter: .contrast,
            title: String(localized: "Contrast", bundle: #bundle, comment: "The inspector's slider of the photo's contrast."),
            track: .plain,
            unit: .percent
          )
        ),
        .slider(
          Row(
            parameter: .highlights,
            title: String(localized: "Highlights", bundle: #bundle, comment: "The photo's bright tones: the inspector's slider that recovers them, and the color grading wheel of them."),
            track: .plain,
            unit: .percent
          )
        ),
        .slider(
          Row(
            parameter: .shadows,
            title: String(localized: "Shadows", bundle: #bundle, comment: "The photo's dark tones: the inspector's slider that lifts or deepens them, and the color grading wheel of them."),
            track: .plain,
            unit: .percent
          )
        ),
        .slider(
          Row(
            parameter: .whites,
            title: String(localized: "Whites", bundle: #bundle, comment: "The inspector's slider that brightens or lowers the photo's brightest tones, as Lightroom's Whites."),
            track: .plain,
            unit: .percent
          )
        ),
        .slider(
          Row(
            parameter: .blacks,
            title: String(localized: "Blacks", bundle: #bundle, comment: "The inspector's slider that lifts or deepens the photo's darkest tones, as Lightroom's Blacks."),
            track: .plain,
            unit: .percent
          )
        ),
      ]
    case .color:
      return [
        .grayPoint,
        .slider(
          Row(
            parameter: .warmth,
            title: String(localized: "Temp", bundle: #bundle, comment: "The inspector's slider that makes the photo warmer or cooler, as Lightroom's Temp (color temperature)."),
            track: .temperature,
            unit: .percent
          )
        ),
        .slider(
          Row(
            parameter: .tint,
            title: String(localized: "Tint", bundle: #bundle, comment: "The inspector's slider that shifts the photo between green and magenta."),
            track: .tint,
            unit: .percent
          )
        ),
        .slider(
          Row(
            parameter: .vibrance,
            title: String(localized: "Vibrance", bundle: #bundle, comment: "The inspector's slider of color intensity that changes muted colors more than saturated ones, as Lightroom's Vibrance."),
            track: .plain,
            unit: .percent
          )
        ),
        .slider(
          Row(
            parameter: .saturation,
            title: String(localized: "Saturation", bundle: #bundle, comment: "Color saturation: the inspector's slider of the photo's, and what VoiceOver reads for a color grading wheel's."),
            track: .plain,
            unit: .percent
          )
        ),
        .colorGrading,
      ]
    case .effects:
      return [
        .slider(
          Row(
            parameter: .texture,
            title: String(localized: "Texture", bundle: #bundle, comment: "The inspector's slider of the photo's fine detail."),
            track: .plain,
            unit: .percent
          )
        ),
        .slider(
          Row(
            parameter: .clarity,
            title: String(localized: "Clarity", bundle: #bundle, comment: "The inspector's slider of the photo's midtone contrast."),
            track: .plain,
            unit: .percent
          )
        ),
        .slider(
          Row(
            parameter: .dehaze,
            title: String(localized: "Dehaze", bundle: #bundle, comment: "The inspector's slider that removes or adds atmospheric haze, as Lightroom's Dehaze."),
            track: .plain,
            unit: .percent
          )
        ),
        .slider(
          Row(
            parameter: .vignette,
            title: String(localized: "Vignette", bundle: #bundle, comment: "The inspector's slider that darkens the photo's edges."),
            track: .plain,
            unit: .percent
          )
        ),
        .grain,
      ]
    }
  }

  /// Whether the card starts expanded even when the section has no values.
  var isExpandedByDefault: Bool {
    switch self {
    case .light, .color:
      return true
    case .effects:
      return false
    }
  }

  var accessibilityIdentifier: String {
    "image-editor.section.\(String(describing: self))"
  }

  /// The section whose card shows `parameter`.
  static func section(containing parameter: Adjustment) -> Self {
    switch parameter {
    case .exposure, .contrast, .highlights, .shadows, .whites, .blacks:
      return .light
    case .warmth, .tint, .vibrance, .saturation, .colorGrading:
      return .color
    case .texture, .clarity, .dehaze, .vignette, .grain:
      return .effects
    }
  }

  /// Whether `feature` sets any of this section's members.
  func hasValues(in feature: ImageEditorFeature) -> Bool {
    members(of: feature) != ImageEditorFeature(crop: feature.crop)
  }

  /// Removes this section's members from `feature`, and nothing else.
  func clear(in feature: inout ImageEditorFeature) {
    copyMembers(from: ImageEditorFeature(crop: feature.crop), to: &feature)
  }

  /// Sets this section's members of `feature` to those of `source`, and
  /// nothing else.
  func copyMembers(from source: ImageEditorFeature, to feature: inout ImageEditorFeature) {
    switch self {
    case .light:
      feature.effects.exposure = source.effects.exposure
      feature.effects.contrast = source.effects.contrast
      feature.effects.highlights = source.effects.highlights
      feature.effects.shadows = source.effects.shadows
      feature.effects.whites = source.effects.whites
      feature.effects.blacks = source.effects.blacks
    case .color:
      feature.effects.whiteBalance = source.effects.whiteBalance
      feature.effects.vibrance = source.effects.vibrance
      feature.effects.saturation = source.effects.saturation
      feature.effects.colorGrading = source.effects.colorGrading
    case .effects:
      feature.effects.texture = source.effects.texture
      feature.effects.clarity = source.effects.clarity
      feature.effects.dehaze = source.effects.dehaze
      feature.vignette = source.vignette
      feature.effects.grain = source.effects.grain
    }
  }

  /// This section's members over `feature`'s crop, nothing else: what its
  /// card shows. Cards compare it, so a drag re-evaluates only the dragged
  /// card.
  func members(of feature: ImageEditorFeature) -> ImageEditorFeature {
    var members = ImageEditorFeature(crop: feature.crop)
    copyMembers(from: feature, to: &members)
    return members
  }

  /// `feature` without any section's members, and without `brightness` and
  /// `gaussianBlur`: what the inspector's Reset writes. Lightroom has neither
  /// of those two, so no card shows them, and Reset removes them so that it
  /// leaves no adjustment the inspector cannot show. The preset, `sharpen`,
  /// `unsharpMask`, `fade`, `custom`, the painted blur and the crop stay.
  static func clearingAll(in feature: ImageEditorFeature) -> ImageEditorFeature {
    var cleared = feature
    for section in allCases {
      section.clear(in: &cleared)
    }
    cleared.effects.brightness = nil
    cleared.effects.gaussianBlur = nil
    return cleared
  }

  // MARK: - Over an edit

  /// Whether `edit` sets any of this section's members, Light's development
  /// exposure included.
  func hasValues(in edit: PhotoEdit) -> Bool {
    members(of: edit) != Self.neutral(over: edit)
  }

  /// Removes this section's members from `edit`, and nothing else: Light
  /// also returns the development's exposure to zero.
  func clear(in edit: inout PhotoEdit) {
    copyMembers(from: Self.neutral(over: edit), to: &edit)
  }

  /// Sets this section's members of `edit` to those of `source`, and nothing
  /// else: Light also copies the development's exposure, and keeps its white
  /// balance. A RAW photo's `effects.exposure`, which its Exposure row does
  /// not show and the editor never writes, is a Light member like any other.
  func copyMembers(from source: PhotoEdit, to edit: inout PhotoEdit) {
    copyMembers(from: source.feature, to: &edit.feature)
    switch self {
    case .light:
      if let exposureEV = source.rawDevelopment?.exposureEV {
        edit.rawDevelopment?.exposureEV = exposureEV
      }
    case .color, .effects:
      break
    }
  }

  /// This section's members over `edit`'s crop, and for a RAW photo over the
  /// shooting settings, nothing else: what its card shows.
  func members(of edit: PhotoEdit) -> PhotoEdit {
    var members = Self.neutral(over: edit)
    copyMembers(from: edit, to: &members)
    return members
  }

  /// `edit` with its feature cleared as `clearingAll(in:)` clears a feature,
  /// and a RAW photo's development returned to the shooting settings: its
  /// exposure, which Light owns, and its white balance, which no card shows
  /// and the editor never writes, as Reset removes brightness and the blur.
  static func clearingAll(in edit: PhotoEdit) -> PhotoEdit {
    PhotoEdit(
      feature: clearingAll(in: edit.feature),
      rawDevelopment: edit.rawDevelopment.map { _ in RAWDevelopment() }
    )
  }

  /// No section's values over `edit`'s crop, and for a RAW photo the shooting
  /// settings.
  private static func neutral(over edit: PhotoEdit) -> PhotoEdit {
    PhotoEdit(
      feature: ImageEditorFeature(crop: edit.feature.crop),
      rawDevelopment: edit.rawDevelopment.map { _ in RAWDevelopment() }
    )
  }

  /// The Color Grading group's sliders under its 3-Way wheels. Their neutral
  /// values are those of a neutral grading, which `AdjustmentChange` removes.
  ///
  /// Computed, because key paths are not `Sendable`.
  static var gradingAxes: [Axis<ColorGradingFeature>] {
    let neutral = ColorGradingFeature()
    return [
      Axis(
        id: "blending",
        title: String(localized: "Blending", bundle: #bundle, comment: "The Color Grading slider of how much the shadows, midtones and highlights corrections overlap."),
        keyPath: \.blending,
        range: 0...100,
        neutralValue: neutral.blending,
        unit: .percent,
        track: .plain
      ),
      Axis(
        id: "balance",
        title: String(localized: "Balance", bundle: #bundle, comment: "The Color Grading slider that shifts the corrections toward the shadows or the highlights."),
        keyPath: \.balance,
        range: -100...100,
        neutralValue: neutral.balance,
        unit: .number,
        track: .plain
      ),
    ]
  }

  /// The Effects card's grain sliders: Grain, the amount, then Size and
  /// Roughness, as in Lightroom's Effects panel. Their neutral values are
  /// those of neutral grain, which `AdjustmentChange` removes.
  ///
  /// Computed, because key paths are not `Sendable`.
  static var grainAxes: [Axis<GrainFeature.CameraRaw>] {
    let neutral = GrainFeature.CameraRaw(amount: 0)
    return [
      Axis(
        id: "amount",
        title: String(localized: "Grain", bundle: #bundle, comment: "The inspector's slider of how much film grain the photo has, as Lightroom's Grain."),
        keyPath: \.amount,
        range: 0...100,
        neutralValue: neutral.amount,
        unit: .number,
        track: .plain
      ),
      Axis(
        id: "size",
        title: String(localized: "Size", bundle: #bundle, comment: "The Grain slider of the size of the grain."),
        keyPath: \.size,
        range: 0...100,
        neutralValue: neutral.size,
        unit: .number,
        track: .plain
      ),
      Axis(
        id: "roughness",
        title: String(localized: "Roughness", bundle: #bundle, comment: "The Grain slider of how uneven the grain is."),
        keyPath: \.roughness,
        range: 0...100,
        neutralValue: neutral.roughness,
        unit: .number,
        track: .plain
      ),
    ]
  }
}

/// One change an inspector control makes.
enum AdjustmentChange: Equatable {

  /// A slider value, written by `Adjustment.apply(sliderValue:to:)`.
  case slider(Adjustment, Double)
  /// Every grading value at once. A neutral grading removes the member.
  case colorGrading(ColorGradingFeature)
  /// Every grain value at once. Neutral grain removes the member.
  case grain(GrainFeature.CameraRaw)
  /// The white balance a gray point solves for; nil removes the member.
  case whiteBalance(WhiteBalanceFeature?)

  /// The control an operation belongs to; the model keeps one operation live
  /// at a time.
  enum Key: Hashable, Sendable {
    case slider(Adjustment)
    case colorGrading
    case grain
    case whiteBalance
  }

  var key: Key {
    switch self {
    case .slider(let parameter, _):
      return .slider(parameter)
    case .colorGrading:
      return .colorGrading
    case .grain:
      return .grain
    case .whiteBalance:
      return .whiteBalance
    }
  }

  /// The section whose members the change edits.
  var section: AdjustmentSection {
    switch self {
    case .slider(let parameter, _):
      return .section(containing: parameter)
    case .colorGrading, .whiteBalance:
      return .color
    case .grain:
      return .effects
    }
  }

  /// Applies the change to `edit`: a slider through
  /// `Adjustment.apply(sliderValue:to:)` over the edit, so Exposure on a RAW
  /// photo sets its development, and every other change to the feature.
  func apply(to edit: inout PhotoEdit) {
    switch self {
    case .slider(let parameter, let sliderValue):
      parameter.apply(sliderValue: sliderValue, to: &edit)
    case .colorGrading, .grain, .whiteBalance:
      apply(to: &edit.feature)
    }
  }

  /// Applies the change to the feature alone, as on a bitmap.
  func apply(to feature: inout ImageEditorFeature) {
    switch self {
    case .slider(let parameter, let sliderValue):
      parameter.apply(sliderValue: sliderValue, to: &feature)
    case .colorGrading(let grading):
      // Keep an authored hue at zero saturation so returning to the wheel
      // keeps the selected hue. Only a complete reset removes the optional
      // feature.
      if grading == ColorGradingFeature() {
        feature.effects.colorGrading = nil
      } else {
        feature.effects.colorGrading = grading
      }
    case .grain(let grain):
      // Keep size, roughness and seed at zero amount so the next edit
      // restores them.
      if grain == GrainFeature.CameraRaw(amount: 0) {
        feature.effects.grain = nil
      } else {
        feature.effects.grain = grain
      }
    case .whiteBalance(let balance):
      feature.effects.whiteBalance = balance
    }
  }
}

extension AdjustmentSection {

  /// The values of sections switched off while the editor is open. View
  /// state: never in the document.
  ///
  /// Switching a section off keeps its members here and removes them from
  /// the edit; switching it on copies them back. Light's include a RAW
  /// photo's development exposure.
  struct Switches: Equatable {

    /// The members of each switched-off section, as `members(of:)` gives
    /// them.
    private(set) var kept: [AdjustmentSection: PhotoEdit] = [:]

    var isEmpty: Bool {
      kept.isEmpty
    }

    /// `.on` while the section has values in `edit`, `.off` while it has
    /// none but kept ones, and nil when there is nothing to switch.
    func state(
      of section: AdjustmentSection,
      in edit: PhotoEdit
    ) -> SwitchState? {
      if section.hasValues(in: edit) {
        return .on
      }
      if kept[section] != nil {
        return .off
      }
      return nil
    }

    /// What the rows show: `edit`, with the kept members copied in while the
    /// section is off.
    func shownEdit(
      for section: AdjustmentSection,
      in edit: PhotoEdit
    ) -> PhotoEdit {
      guard section.hasValues(in: edit) == false, let keptMembers = kept[section] else {
        return edit
      }

      var shown = edit
      section.copyMembers(from: keptMembers, to: &shown)
      return shown
    }

    func keptEdit(for section: AdjustmentSection) -> PhotoEdit? {
      kept[section]
    }

    /// Keeps the section's members of `edit`, before switching it off
    /// removes them. Does nothing when the section has no values in `edit`.
    mutating func keep(_ section: AdjustmentSection, from edit: PhotoEdit) {
      guard section.hasValues(in: edit) else {
        return
      }

      kept[section] = section.members(of: edit)
    }

    mutating func forget(_ section: AdjustmentSection) {
      kept[section] = nil
    }

    /// Forgets the color grading Color keeps, and Color itself when it then
    /// keeps nothing else.
    mutating func forgetColorGrading() {
      guard var members = kept[.color] else {
        return
      }

      members.feature.effects.colorGrading = nil
      if AdjustmentSection.color.hasValues(in: members) {
        kept[.color] = members
      } else {
        kept[.color] = nil
      }
    }

    mutating func forgetAll() {
      kept.removeAll()
    }

    /// Forgets the sections that have values in `edit` (an undo brought them
    /// back).
    mutating func follow(_ edit: PhotoEdit) {
      kept = kept.filter { section, _ in section.hasValues(in: edit) == false }
    }
  }
}
