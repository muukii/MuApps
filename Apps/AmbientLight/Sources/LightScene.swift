import SwiftUI

/// A stable, user-facing identity for every light available in Calm Light.
///
/// Raw values remain stable for retained scenes. A removed scene's identifier
/// becomes invalid, allowing the caller to restore the default light instead.
enum LightScene: Int, CaseIterable, Identifiable {

  case ambientFog = 0
  case candle = 3
  case aurora = 1
  case plasma = 2

  var id: Int { rawValue }

  var title: LocalizedStringResource {
    switch self {
    case .ambientFog:
      "Amber Fog"
    case .candle:
      "Candle"
    case .aurora:
      "Aurora"
    case .plasma:
      "Color Tide"
    }
  }

  var summary: LocalizedStringResource {
    switch self {
    case .ambientFog:
      "A warm glow with candlelight flicker"
    case .candle:
      "A single flame that stirs when the air moves"
    case .aurora:
      "Cool ribbons moving upward"
    case .plasma:
      "Saturated color in motion"
    }
  }

  var adjustmentHint: LocalizedStringResource {
    switch self {
    case .ambientFog:
      "Drag across for flicker and upward for brightness"
    case .candle:
      "Drag across for draft and upward for glow size"
    case .aurora:
      "Drag across for motion and upward for height"
    case .plasma:
      "Drag across for motion and upward for detail"
    }
  }

  var positionText: String {
    let position = Self.allCases.firstIndex(of: self).map { $0 + 1 } ?? 1
    return "\(position.formatted(.number.precision(.integerLength(2)))) / \(Self.allCases.count.formatted(.number.precision(.integerLength(2))))"
  }
}
