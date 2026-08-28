//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// Spatial granularity used by VideoToolbox motion estimation.
public enum StabilizationMotionVectorBlockSize: Int, Equatable, Sendable {
  /// Produces one vector for each 4×4 source region.
  case fourByFour = 4

  /// Produces one vector for each 16×16 source region.
  case sixteenBySixteen = 16
}

/// Hardware-analysis policy retained independently from authored plan settings.
///
/// Changing this value invalidates source analysis, while changing
/// `StabilizationSettings` only rebuilds the inexpensive stabilization plan.
public struct StabilizationMotionAnalyzerConfiguration: Equatable, Sendable {

  /// Matches VideoToolbox defaults until physical-device quality measurement
  /// justifies a different Farg policy.
  public static let standard = StabilizationMotionAnalyzerConfiguration()

  /// Search-block size used to produce the dense motion-vector field.
  public let blockSize: StabilizationMotionVectorBlockSize

  /// Whether VideoToolbox performs its higher-quality multipass search.
  public let usesMultiPassSearch: Bool

  /// Minimum block-local luma-gradient energy accepted as trackable imagery.
  ///
  /// VideoToolbox exposes no per-vector validity or confidence. A flat frame
  /// region can therefore return a perfectly uniform but unsupported zero
  /// vector. Blocks below this threshold are excluded before global fitting;
  /// too few distributed blocks reset the camera path instead of inventing
  /// reliable motion.
  public let minimumTextureGradientEnergy: Double

  /// Label reported by VideoToolbox for resource tracking.
  public let label: String?

  /// Creates immutable hardware-analysis policy.
  public init(
    blockSize: StabilizationMotionVectorBlockSize = .sixteenBySixteen,
    usesMultiPassSearch: Bool = false,
    minimumTextureGradientEnergy: Double = 0.002,
    label: String? = "app.muukii.farg.stabilization"
  ) {
    self.blockSize = blockSize
    self.usesMultiPassSearch = usesMultiPassSearch
    self.minimumTextureGradientEnergy =
      minimumTextureGradientEnergy.isFinite
      ? max(minimumTextureGradientEnergy, 0)
      : 0
    self.label = label
  }
}
