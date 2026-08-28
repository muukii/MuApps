//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import Foundation

/// One orientation-preserving 2D similarity transform in isotropic coordinates.
///
/// The transform maps a reference point to its destination by applying uniform
/// scale and counterclockwise rotation around the origin, followed by
/// translation. Stabilization centers display geometry at the origin and makes
/// one coordinate unit equal to the display's longer dimension. Equal x and y
/// distances therefore represent equal pixel distances even for a non-square
/// movie, while the same plan can still drive Preview and Export resolutions.
public struct StabilizationSimilarityTransform: Equatable, Sendable {

  /// The identity transform.
  public static let identity = StabilizationSimilarityTransform(
    validatedTranslation: .zero,
    rotationRadians: 0,
    scale: 1
  )

  /// Translation measured relative to the display's longer dimension.
  public let translation: CGPoint

  /// Counterclockwise rotation in radians.
  ///
  /// The value is intentionally not wrapped to ±π. An accumulated camera path
  /// can therefore remain continuous across a complete rotation.
  public let rotationRadians: Double

  /// Uniform scale. Every valid transform has a finite value greater than zero.
  public let scale: Double

  /// Creates a validated similarity transform.
  public init(
    translation: CGPoint = .zero,
    rotationRadians: Double = 0,
    scale: Double = 1
  ) throws {
    guard
      translation.x.isFinite,
      translation.y.isFinite,
      rotationRadians.isFinite,
      scale.isFinite,
      scale > 0
    else {
      throw StabilizationError.invalidSimilarityTransform
    }
    self.init(
      validatedTranslation: translation,
      rotationRadians: rotationRadians,
      scale: scale
    )
  }

  /// The equivalent Core Graphics affine transform.
  public var affineTransform: CGAffineTransform {
    let cosine = cos(rotationRadians) * scale
    let sine = sin(rotationRadians) * scale
    return CGAffineTransform(
      a: cosine,
      b: sine,
      c: -sine,
      d: cosine,
      tx: translation.x,
      ty: translation.y
    )
  }

  /// Applies this transform to one normalized point.
  public func applying(to point: CGPoint) -> CGPoint {
    point.applying(affineTransform)
  }

  /// Returns a transform that applies this transform and then `next`.
  public func followed(
    by next: StabilizationSimilarityTransform
  ) throws -> StabilizationSimilarityTransform {
    let translated = next.applyingLinearPart(to: translation)
    return try StabilizationSimilarityTransform(
      translation: CGPoint(
        x: translated.x + next.translation.x,
        y: translated.y + next.translation.y
      ),
      rotationRadians: rotationRadians + next.rotationRadians,
      scale: scale * next.scale
    )
  }

  /// Returns the inverse mapping.
  public func inverted() throws -> StabilizationSimilarityTransform {
    let inverseScale = 1 / scale
    let inverseRotation = -rotationRadians
    let inverse = try StabilizationSimilarityTransform(
      translation: .zero,
      rotationRadians: inverseRotation,
      scale: inverseScale
    )
    let translated = inverse.applyingLinearPart(to: translation)
    return try StabilizationSimilarityTransform(
      translation: CGPoint(x: -translated.x, y: -translated.y),
      rotationRadians: inverseRotation,
      scale: inverseScale
    )
  }

  /// Interpolates translation and the unwrapped rotation linearly, and scale
  /// logarithmically so every intermediate transform remains invertible.
  public func interpolated(
    to destination: StabilizationSimilarityTransform,
    progress: Double
  ) throws -> StabilizationSimilarityTransform {
    let progress = min(max(progress, 0), 1)
    let inverseProgress = 1 - progress
    return try StabilizationSimilarityTransform(
      translation: CGPoint(
        x: translation.x * inverseProgress + destination.translation.x * progress,
        y: translation.y * inverseProgress + destination.translation.y * progress
      ),
      rotationRadians:
        rotationRadians * inverseProgress
        + destination.rotationRadians * progress,
      scale: exp(log(scale) * inverseProgress + log(destination.scale) * progress)
    )
  }

  private init(
    validatedTranslation: CGPoint,
    rotationRadians: Double,
    scale: Double
  ) {
    self.translation = validatedTranslation
    self.rotationRadians = rotationRadians
    self.scale = scale
  }

  private func applyingLinearPart(to point: CGPoint) -> CGPoint {
    let cosine = cos(rotationRadians) * scale
    let sine = sin(rotationRadians) * scale
    return CGPoint(
      x: cosine * point.x - sine * point.y,
      y: sine * point.x + cosine * point.y
    )
  }
}
