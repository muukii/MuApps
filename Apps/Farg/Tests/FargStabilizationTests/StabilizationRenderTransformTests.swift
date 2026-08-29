//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreImage
import CoreMedia
import Testing

@testable import FargStabilization

@Suite("Stabilization render transform")
struct StabilizationRenderTransformTests {

  @Test
  func identityPreservesAnOffsetRenderExtent() throws {
    let renderExtent = CGRect(x: 17, y: 29, width: 960, height: 540)
    let transform = try StabilizationRenderTransform.affineTransform(
      for: sample(transform: .identity),
      sourceDisplaySize: CGSize(width: 1_920, height: 1_080),
      renderExtent: renderExtent
    )

    expectClose(transform, .identity)
  }

  @Test
  func normalizedTranslationUsesTheSourceLongDimensionAtRenderScale() throws {
    let normalizedTransform = try StabilizationSimilarityTransform(
      translation: CGPoint(x: 0.1, y: -0.05)
    )

    let transform = try StabilizationRenderTransform.affineTransform(
      for: sample(transform: normalizedTransform),
      sourceDisplaySize: CGSize(width: 1_920, height: 1_080),
      renderExtent: CGRect(x: 10, y: 20, width: 960, height: 540)
    )

    expectClose(transform.tx, 96)
    expectClose(transform.ty, -48)
  }

  @Test
  func rotationConjugatesUnequalRoundedRenderScalesAroundTheExactCenter() throws {
    let normalizedTransform = try StabilizationSimilarityTransform(
      rotationRadians: .pi / 2
    )
    let renderExtent = CGRect(x: 11, y: 23, width: 1_000, height: 560)

    let transform = try StabilizationRenderTransform.affineTransform(
      for: sample(transform: normalizedTransform),
      sourceDisplaySize: CGSize(width: 1_920, height: 1_080),
      renderExtent: renderExtent
    )
    let transformedCenter = CGPoint(
      x: renderExtent.midX,
      y: renderExtent.midY
    ).applying(transform)

    expectClose(transformedCenter.x, renderExtent.midX)
    expectClose(transformedCenter.y, renderExtent.midY)
    expectClose(transform.b, 560 / (1_000 * 1_080 / 1_920))
    expectClose(transform.c, -(1_000 * 1_080 / 1_920) / 560)
  }

  @Test
  func imageAdapterCropsBackToTheRequestedExtent() throws {
    let renderExtent = CGRect(x: 7, y: 13, width: 320, height: 180)
    let transform = try StabilizationSimilarityTransform(
      rotationRadians: 0.05,
      scale: 1.1
    )
    let image = CIImage(color: .red).cropped(to: renderExtent)

    let result = try StabilizationRenderTransform.apply(
      sample(transform: transform),
      sourceDisplaySize: CGSize(width: 1_920, height: 1_080),
      to: image,
      renderExtent: renderExtent
    )

    #expect(result.extent == renderExtent)
  }

  @Test
  func invalidRenderExtentProducesTheTypedError() throws {
    let invalidExtent = CGRect(x: 0, y: 0, width: 0, height: 180)

    #expect(throws: StabilizationRenderError.invalidRenderExtent(invalidExtent)) {
      try StabilizationRenderTransform.affineTransform(
        for: sample(transform: .identity),
        sourceDisplaySize: CGSize(width: 1_920, height: 1_080),
        renderExtent: invalidExtent
      )
    }
  }
}

private func sample(
  transform: StabilizationSimilarityTransform
) -> StabilizationPlanSample {
  StabilizationPlanSample(
    presentationTime: .zero,
    sourceToOutputTransform: transform,
    cropScale: transform.scale,
    confidence: 1,
    pathSegmentIndex: 0
  )
}

private func expectClose(
  _ actual: CGAffineTransform,
  _ expected: CGAffineTransform,
  tolerance: Double = 1e-9
) {
  expectClose(actual.a, expected.a, tolerance: tolerance)
  expectClose(actual.b, expected.b, tolerance: tolerance)
  expectClose(actual.c, expected.c, tolerance: tolerance)
  expectClose(actual.d, expected.d, tolerance: tolerance)
  expectClose(actual.tx, expected.tx, tolerance: tolerance)
  expectClose(actual.ty, expected.ty, tolerance: tolerance)
}

private func expectClose(
  _ actual: Double,
  _ expected: Double,
  tolerance: Double = 1e-9
) {
  #expect(abs(actual - expected) <= tolerance)
}
