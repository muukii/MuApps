//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// The editor's film-grain controls: the switch and the grain parameters.
///
/// Turning grain off keeps Intensity and Size, so turning it on again restores
/// them. Only enabled settings contribute a ``FilmGrainFeature`` to the frame.
package nonisolated struct FilmGrainSettings: Equatable, Sendable {

  /// The user-facing range shared by `intensity` and `size`.
  package static let valueRange = 1...100

  /// Whether the grain overlay participates in preview and export.
  package var isEnabled: Bool

  /// The visibility of the grain texture.
  package var intensity: Int {
    didSet {
      intensity = Self.clamped(intensity)
    }
  }

  /// The relative grain-particle size.
  package var size: Int {
    didSet {
      size = Self.clamped(size)
    }
  }

  /// Creates grain settings, normalizing both values to the supported range.
  package init(
    isEnabled: Bool = false,
    intensity: Int = 50,
    size: Int = 50
  ) {
    self.isEnabled = isEnabled
    self.intensity = Self.clamped(intensity)
    self.size = Self.clamped(size)
  }

  /// The grain evaluated over each frame, or `nil` while grain is off.
  package var feature: FilmGrainFeature? {
    guard isEnabled else { return nil }
    return FilmGrainFeature(intensity: intensity, size: size)
  }

  private static func clamped(_ value: Int) -> Int {
    min(max(value, valueRange.lowerBound), valueRange.upperBound)
  }
}
