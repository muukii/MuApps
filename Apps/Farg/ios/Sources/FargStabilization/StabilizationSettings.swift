//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// Parameters that derive a renderable plan from source motion analysis.
///
/// These settings do not change the expensive VideoToolbox observations.
/// A caller can therefore retain one `StabilizationAnalysis` and rebuild the
/// plan interactively when Strength or crop policy changes.
public struct StabilizationSettings: Equatable, Sendable {

  /// The authored range used when blending raw and smoothed camera paths.
  public static let strengthRange = 0.0...1.0

  /// A balanced starting point for ordinary handheld footage.
  public static let standard = StabilizationSettings()

  /// Zero preserves the recorded path and one applies the complete correction.
  public var strength: Double {
    didSet {
      strength = Self.normalizedStrength(strength)
    }
  }

  /// Nominal temporal scale, in seconds, used to smooth each camera path.
  ///
  /// A larger value preserves a lower-frequency camera path and therefore
  /// removes more rapid motion. The bidirectional state-space response has no
  /// hard cutoff, but path boundaries remain strict and are never crossed.
  public var smoothingRadius: TimeInterval {
    didSet {
      smoothingRadius = Self.normalizedSmoothingRadius(smoothingRadius)
    }
  }

  /// The largest uniform zoom automatic crop may apply to avoid uncovered pixels.
  ///
  /// The strict planner fails explicitly when the requested camera correction
  /// cannot fit inside this bound. An adaptive planner may instead return a
  /// lower applied Strength together with explicit resolution metadata; it
  /// never weakens the authored value without reporting that result. Avoiding
  /// sampling outside the source additionally requires the renderer's filter
  /// footprint to fit inside `samplingSafetyInsetPixels`.
  public var maximumAutomaticScale: Double {
    didSet {
      maximumAutomaticScale = Self.normalizedMaximumScale(
        maximumAutomaticScale
      )
    }
  }

  /// Source-pixel margin reserved around the sampled image during automatic crop.
  ///
  /// The no-black-border guarantee assumes the renderer's reconstruction filter
  /// reaches no farther than this many source pixels beyond each sample center.
  /// A wider filter footprint requires a matching larger inset. Zero requests
  /// exact geometric containment without an additional sampling margin. A
  /// Strength value of zero is an exact bypass and applies no safety crop.
  public var samplingSafetyInsetPixels: Double {
    didSet {
      samplingSafetyInsetPixels = Self.normalizedSamplingSafetyInsetPixels(
        samplingSafetyInsetPixels
      )
    }
  }

  /// Creates plan settings while normalizing values to their valid domains.
  public init(
    strength: Double = 1,
    smoothingRadius: TimeInterval = 0.5,
    maximumAutomaticScale: Double = 1.25,
    samplingSafetyInsetPixels: Double = 2
  ) {
    self.strength = Self.normalizedStrength(strength)
    self.smoothingRadius = Self.normalizedSmoothingRadius(smoothingRadius)
    self.maximumAutomaticScale = Self.normalizedMaximumScale(
      maximumAutomaticScale
    )
    self.samplingSafetyInsetPixels = Self.normalizedSamplingSafetyInsetPixels(
      samplingSafetyInsetPixels
    )
  }

  private static func normalizedStrength(_ value: Double) -> Double {
    guard value.isFinite else { return strengthRange.lowerBound }
    return min(max(value, strengthRange.lowerBound), strengthRange.upperBound)
  }

  private static func normalizedSmoothingRadius(_ value: TimeInterval) -> TimeInterval {
    guard value.isFinite else { return 0 }
    return max(value, 0)
  }

  private static func normalizedMaximumScale(_ value: Double) -> Double {
    guard value.isFinite else { return 1 }
    return max(value, 1)
  }

  private static func normalizedSamplingSafetyInsetPixels(_ value: Double) -> Double {
    guard value.isFinite else { return 0 }
    return max(value, 0)
  }
}
