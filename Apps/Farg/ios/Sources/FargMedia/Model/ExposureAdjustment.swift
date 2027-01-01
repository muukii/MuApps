//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import Foundation

/// An exposure adjustment authored in photographic exposure-value units.
///
/// Färg applies this value before Tone Curve and the fixed grade, so changing
/// Exposure changes both downstream responses. The type owns the editor's
/// supported range while Brightroom evaluates the image effect.
package nonisolated struct ExposureAdjustment: Equatable, Sendable {

  /// The exposure-value range presented by the editor.
  package static let supportedEVRange = -2.0...2.0

  /// The smallest exposure-value increment authored by the editor slider.
  package static let evStep = 0.1

  /// The identity adjustment used by a new editing session.
  package static let neutral = ExposureAdjustment()

  /// The authored exposure offset in EV.
  package var ev: Double {
    didSet {
      ev = Self.clamped(ev)
    }
  }

  /// Whether the adjustment leaves input color values unchanged.
  package var isNeutral: Bool {
    abs(ev) <= 0.0001
  }

  /// Creates an adjustment and clamps it to the editor's supported range.
  package init(ev: Double = 0) {
    self.ev = Self.clamped(ev)
  }

  /// The Brightroom feature compiled into Färg's frame feature, or `nil`
  /// while the adjustment is neutral.
  package var feature: ExposureFeature? {
    guard isNeutral == false else { return nil }
    return ExposureFeature(ev: ev)
  }

  private static func clamped(_ value: Double) -> Double {
    min(max(value, supportedEVRange.lowerBound), supportedEVRange.upperBound)
  }
}
