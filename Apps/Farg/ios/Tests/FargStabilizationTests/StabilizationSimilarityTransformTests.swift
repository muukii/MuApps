//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import Testing

@testable import FargStabilization

@Suite("Stabilization similarity transform")
struct StabilizationSimilarityTransformTests {

  @Test
  func compositionAppliesTransformsInDocumentedOrder() throws {
    let first = try StabilizationSimilarityTransform(
      translation: CGPoint(x: 0.08, y: -0.03),
      rotationRadians: 0.17,
      scale: 1.08
    )
    let second = try StabilizationSimilarityTransform(
      translation: CGPoint(x: -0.02, y: 0.06),
      rotationRadians: -0.09,
      scale: 0.94
    )
    let point = CGPoint(x: 0.23, y: -0.11)

    let composed = try first.followed(by: second)
    let expected = second.applying(to: first.applying(to: point))
    let actual = composed.applying(to: point)

    expectClose(actual.x, expected.x)
    expectClose(actual.y, expected.y)
  }

  @Test
  func inverseRoundTripsNormalizedPoints() throws {
    let transform = try StabilizationSimilarityTransform(
      translation: CGPoint(x: -0.07, y: 0.04),
      rotationRadians: 0.31,
      scale: 1.12
    )
    let point = CGPoint(x: -0.29, y: 0.18)

    let roundTripped = try transform.inverted().applying(
      to: transform.applying(to: point)
    )

    expectClose(roundTripped.x, point.x)
    expectClose(roundTripped.y, point.y)
  }

  @Test
  func interpolationKeepsUnwrappedRotationContinuous() throws {
    let source = try StabilizationSimilarityTransform(
      rotationRadians: .pi * 0.9,
      scale: 1
    )
    let destination = try StabilizationSimilarityTransform(
      rotationRadians: .pi * 1.1,
      scale: 1.21
    )

    let midpoint = try source.interpolated(to: destination, progress: 0.5)

    expectClose(midpoint.rotationRadians, .pi)
    expectClose(midpoint.scale, 1.1)
  }
}

private func expectClose(
  _ actual: CGFloat,
  _ expected: CGFloat,
  tolerance: CGFloat = 1e-10
) {
  #expect(abs(actual - expected) <= tolerance)
}

private func expectClose(
  _ actual: Double,
  _ expected: Double,
  tolerance: Double = 1e-10
) {
  #expect(abs(actual - expected) <= tolerance)
}
