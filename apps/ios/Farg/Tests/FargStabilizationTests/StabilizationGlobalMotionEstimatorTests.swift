//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreMedia
import Testing

@testable import FargStabilization

@Suite("Stabilization global motion")
struct StabilizationGlobalMotionEstimatorTests {

  @Test
  func robustFitRecoversSimilarityThroughForegroundOutliers() throws {
    let expected = try StabilizationSimilarityTransform(
      translation: CGPoint(x: 0.031, y: -0.018),
      rotationRadians: 0.042,
      scale: 1.012
    )
    let referencePoints = [
      CGPoint(x: -0.4, y: -0.2),
      CGPoint(x: -0.2, y: -0.2),
      CGPoint(x: 0, y: -0.2),
      CGPoint(x: 0.2, y: -0.2),
      CGPoint(x: 0.4, y: -0.2),
      CGPoint(x: -0.4, y: 0),
      CGPoint(x: -0.2, y: 0),
      CGPoint(x: 0, y: 0),
      CGPoint(x: 0.2, y: 0),
      CGPoint(x: 0.4, y: 0),
      CGPoint(x: -0.4, y: 0.2),
      CGPoint(x: -0.2, y: 0.2),
      CGPoint(x: 0, y: 0.2),
      CGPoint(x: 0.2, y: 0.2),
      CGPoint(x: 0.4, y: 0.2),
    ]
    var correspondences = referencePoints.map { point in
      StabilizationPointCorrespondence(
        referencePoint: point,
        currentPoint: expected.applying(to: point)
      )
    }
    correspondences.append(contentsOf: [
      .init(
        referencePoint: CGPoint(x: -0.35, y: -0.1),
        currentPoint: CGPoint(x: 0.31, y: 0.22)
      ),
      .init(
        referencePoint: CGPoint(x: -0.1, y: 0.15),
        currentPoint: CGPoint(x: 0.38, y: -0.21)
      ),
      .init(
        referencePoint: CGPoint(x: 0.1, y: -0.15),
        currentPoint: CGPoint(x: -0.32, y: 0.24)
      ),
      .init(
        referencePoint: CGPoint(x: 0.35, y: 0.1),
        currentPoint: CGPoint(x: -0.28, y: -0.19)
      ),
      .init(
        referencePoint: CGPoint(x: -0.3, y: 0.19),
        currentPoint: CGPoint(x: 0.27, y: -0.23)
      ),
      .init(
        referencePoint: CGPoint(x: 0.3, y: -0.19),
        currentPoint: CGPoint(x: -0.25, y: 0.21)
      ),
    ])

    let fit = try StabilizationGlobalMotionEstimator().estimate(
      correspondences: correspondences
    )

    expectClose(fit.transform.translation.x, expected.translation.x)
    expectClose(fit.transform.translation.y, expected.translation.y)
    expectClose(fit.transform.rotationRadians, expected.rotationRadians)
    expectClose(fit.transform.scale, expected.scale)
    #expect(fit.inlierCount == referencePoints.count)
    #expect(fit.confidence > 0.7)
  }

  @Test
  func localizedForegroundMajorityDoesNotOverrideDistributedCameraMotion() throws {
    let expectedCameraMotion = try StabilizationSimilarityTransform(
      translation: CGPoint(x: 0.027, y: -0.016),
      rotationRadians: 0.025,
      scale: 1.008
    )
    let foregroundMotion = try StabilizationSimilarityTransform(
      translation: CGPoint(x: -0.09, y: 0.065),
      rotationRadians: -0.03,
      scale: 0.985
    )
    let distributedBackgroundPoints = [
      CGPoint(x: -0.4, y: -0.3),
      CGPoint(x: -0.25, y: -0.2),
      CGPoint(x: -0.1, y: -0.1),
      CGPoint(x: 0.1, y: -0.1),
      CGPoint(x: 0.25, y: -0.2),
      CGPoint(x: 0.4, y: -0.3),
      CGPoint(x: -0.4, y: 0.3),
      CGPoint(x: -0.25, y: 0.2),
      CGPoint(x: -0.1, y: 0.1),
      CGPoint(x: 0.1, y: 0.1),
      CGPoint(x: 0.25, y: 0.2),
      CGPoint(x: 0.4, y: 0.3),
    ]
    let localizedForegroundPoints = (0..<5).flatMap { column in
      (0..<4).map { row in
        CGPoint(
          x: -0.46 + CGFloat(column) * 0.07,
          y: -0.38 + CGFloat(row) * 0.08
        )
      }
    }
    let correspondences =
      distributedBackgroundPoints.map { point in
        StabilizationPointCorrespondence(
          referencePoint: point,
          currentPoint: expectedCameraMotion.applying(to: point)
        )
      }
      + localizedForegroundPoints.map { point in
        StabilizationPointCorrespondence(
          referencePoint: point,
          currentPoint: foregroundMotion.applying(to: point)
        )
      }

    let fit = try StabilizationGlobalMotionEstimator().estimate(
      correspondences: correspondences
    )

    expectClose(fit.transform.translation.x, expectedCameraMotion.translation.x)
    expectClose(fit.transform.translation.y, expectedCameraMotion.translation.y)
    expectClose(fit.transform.rotationRadians, expectedCameraMotion.rotationRadians)
    expectClose(fit.transform.scale, expectedCameraMotion.scale)
    #expect(fit.inlierCount == distributedBackgroundPoints.count)
  }

  @Test
  func distinctNearCompetingGlobalMotionsAreRejectedAsAmbiguous() throws {
    let firstMotion = try StabilizationSimilarityTransform(
      translation: CGPoint(x: -0.045, y: 0.012),
      rotationRadians: 0.01,
      scale: 1.005
    )
    let secondMotion = try StabilizationSimilarityTransform(
      translation: CGPoint(x: 0.042, y: -0.015),
      rotationRadians: -0.012,
      scale: 0.995
    )
    let distributedPoints = [
      CGPoint(x: -0.4, y: -0.3),
      CGPoint(x: -0.25, y: -0.2),
      CGPoint(x: -0.1, y: -0.1),
      CGPoint(x: 0.1, y: -0.1),
      CGPoint(x: 0.25, y: -0.2),
      CGPoint(x: 0.4, y: -0.3),
      CGPoint(x: -0.4, y: 0.3),
      CGPoint(x: -0.25, y: 0.2),
      CGPoint(x: -0.1, y: 0.1),
      CGPoint(x: 0.1, y: 0.1),
      CGPoint(x: 0.25, y: 0.2),
      CGPoint(x: 0.4, y: 0.3),
    ]
    let correspondences = distributedPoints.flatMap { point in
      [
        StabilizationPointCorrespondence(
          referencePoint: point,
          currentPoint: firstMotion.applying(to: point)
        ),
        StabilizationPointCorrespondence(
          referencePoint: point,
          currentPoint: secondMotion.applying(to: point)
        ),
      ]
    }

    #expect(throws: StabilizationError.cannotFitGlobalMotion) {
      try StabilizationGlobalMotionEstimator().estimate(
        correspondences: correspondences
      )
    }
  }

  @Test
  func invalidAndDegeneratePointsDoNotProduceCameraMotion() throws {
    let correspondences = (0..<12).map { _ in
      StabilizationPointCorrespondence(
        referencePoint: CGPoint(x: 0.1, y: 0.1),
        currentPoint: CGPoint(x: 0.2, y: 0.2)
      )
    }

    #expect(throws: StabilizationError.cannotFitGlobalMotion) {
      try StabilizationGlobalMotionEstimator().estimate(
        correspondences: correspondences
      )
    }
  }

  @Test
  func failedFitStartsANewPathSegmentInsteadOfInventingMotion() throws {
    let estimator = StabilizationObservationEstimator()
    let time = CMTime(value: 1, timescale: 30)

    let observation = try estimator.makeObservation(
      referenceTime: .zero,
      presentationTime: time,
      correspondences: []
    )

    #expect(observation.startsNewPathSegment)
    #expect(observation.pathBoundaryReason == .trackingLoss)
    #expect(observation.referenceToCurrentTransform == .identity)
    #expect(observation.confidence == 0)
  }
}

private func expectClose(
  _ actual: CGFloat,
  _ expected: CGFloat,
  tolerance: CGFloat = 1e-8
) {
  #expect(abs(actual - expected) <= tolerance)
}

private func expectClose(
  _ actual: Double,
  _ expected: Double,
  tolerance: Double = 1e-8
) {
  #expect(abs(actual - expected) <= tolerance)
}
