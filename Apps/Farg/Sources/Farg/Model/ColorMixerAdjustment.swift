//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// A fixed hue region in Farg's perceptual Color Mixer.
///
/// Declaration order is render-significant and follows the cyclic sequence
/// used by the packed Metal parameters. Additions therefore require a render
/// semantic-version change rather than an insertion into this list.
nonisolated enum ColorMixerBand: Int, CaseIterable, Hashable, Identifiable,
  Sendable
{
  case red
  case orange
  case yellow
  case green
  case aqua
  case blue
  case purple
  case magenta

  /// Stable control identity matching the render-significant band slot.
  var id: Self { self }
}

/// Perceptual corrections authored for one Color Mixer band.
nonisolated struct ColorMixerBandAdjustment: Equatable, Sendable {

  /// The supported range shared by Hue, Saturation, and Luminance.
  static let supportedRange = -100.0...100.0

  /// Moves the band center toward its previous or next perceptual anchor.
  var hue: Double { didSet { hue = Self.clamped(hue) } }

  /// Scales chroma from zero through twice its original value.
  var saturation: Double { didSet { saturation = Self.clamped(saturation) } }

  /// Scales OKLab lightness from one half through twice its original value.
  var luminance: Double { didSet { luminance = Self.clamped(luminance) } }

  /// Whether all three authored corrections leave pixels unchanged.
  var isNeutral: Bool {
    hue == 0 && saturation == 0 && luminance == 0
  }

  /// Creates a band adjustment and clamps every axis to `-100...100`.
  init(hue: Double = 0, saturation: Double = 0, luminance: Double = 0) {
    self.hue = Self.clamped(hue)
    self.saturation = Self.clamped(saturation)
    self.luminance = Self.clamped(luminance)
  }

  private static func clamped(_ value: Double) -> Double {
    min(max(value, supportedRange.lowerBound), supportedRange.upperBound)
  }
}

/// The complete eight-band Color Mixer adjustment.
///
/// Fixed stored slots make missing and duplicate bands unrepresentable while
/// the typed subscript keeps render packing independent of UI collections.
nonisolated struct ColorMixerAdjustment: Equatable, Sendable {

  /// The identity adjustment used by a new editing session.
  static let neutral = ColorMixerAdjustment()

  var red: ColorMixerBandAdjustment
  var orange: ColorMixerBandAdjustment
  var yellow: ColorMixerBandAdjustment
  var green: ColorMixerBandAdjustment
  var aqua: ColorMixerBandAdjustment
  var blue: ColorMixerBandAdjustment
  var purple: ColorMixerBandAdjustment
  var magenta: ColorMixerBandAdjustment

  /// Whether every fixed band leaves color unchanged.
  var isNeutral: Bool {
    ColorMixerBand.allCases.allSatisfy { self[$0].isNeutral }
  }

  init(
    red: ColorMixerBandAdjustment = .init(),
    orange: ColorMixerBandAdjustment = .init(),
    yellow: ColorMixerBandAdjustment = .init(),
    green: ColorMixerBandAdjustment = .init(),
    aqua: ColorMixerBandAdjustment = .init(),
    blue: ColorMixerBandAdjustment = .init(),
    purple: ColorMixerBandAdjustment = .init(),
    magenta: ColorMixerBandAdjustment = .init()
  ) {
    self.red = red
    self.orange = orange
    self.yellow = yellow
    self.green = green
    self.aqua = aqua
    self.blue = blue
    self.purple = purple
    self.magenta = magenta
  }

  /// Accesses the one and only stored value for a band.
  subscript(_ band: ColorMixerBand) -> ColorMixerBandAdjustment {
    get {
      switch band {
      case .red: red
      case .orange: orange
      case .yellow: yellow
      case .green: green
      case .aqua: aqua
      case .blue: blue
      case .purple: purple
      case .magenta: magenta
      }
    }
    set {
      switch band {
      case .red: red = newValue
      case .orange: orange = newValue
      case .yellow: yellow = newValue
      case .green: green = newValue
      case .aqua: aqua = newValue
      case .blue: blue = newValue
      case .purple: purple = newValue
      case .magenta: magenta = newValue
      }
    }
  }
}
