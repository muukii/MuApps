//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreMedia
import Testing

@testable import FargStabilization

@Suite("Stabilization planning")
struct StabilizationPlannerTests {

  @Test
  func zeroStrengthProducesExactIdentityWithoutCropping() throws {
    let analysis = try makeTranslationAnalysis(
      times: [0, 0.1, 0.2, 0.3, 0.4],
      cameraPositions: [0, 0.03, -0.02, 0.04, 0]
    )

    let plan = try StabilizationPlanner().makePlan(
      from: analysis,
      settings: StabilizationSettings(
        strength: 0,
        smoothingRadius: 0.3,
        maximumAutomaticScale: 2
      )
    )

    #expect(
      plan.samples.allSatisfy {
        $0.sourceToOutputTransform == .identity && $0.cropScale == 1
      })
  }

  @Test
  func localLinearSmoothingPreservesConstantVelocityAtIrregularTimes() throws {
    let times = [0.0, 0.07, 0.19, 0.34, 0.52, 0.79]
    let cameraPositions = times.map { 0.08 * $0 }
    let analysis = try makeTranslationAnalysis(
      times: times,
      cameraPositions: cameraPositions
    )

    let plan = try StabilizationPlanner().makePlan(
      from: analysis,
      settings: StabilizationSettings(
        strength: 1,
        smoothingRadius: 0.3,
        maximumAutomaticScale: 2
      )
    )

    for keyframe in plan.keyframes {
      expectClose(keyframe.unzoomedTransform.translation.x, 0, tolerance: 1e-9)
      expectClose(keyframe.unzoomedTransform.translation.y, 0, tolerance: 1e-9)
      expectClose(keyframe.unzoomedTransform.rotationRadians, 0, tolerance: 1e-9)
      expectClose(keyframe.unzoomedTransform.scale, 1, tolerance: 1e-9)
    }
  }

  @Test
  func largeHighFrameRatePathIsDeterministic() throws {
    let frameCount = 7_200
    let frameDuration = 1.0 / 120.0
    let times = (0..<frameCount).map { Double($0) * frameDuration }
    let cameraPositions = times.map { $0 * 0.002 }
    let analysis = try makeTranslationAnalysis(
      times: times,
      cameraPositions: cameraPositions
    )
    let settings = StabilizationSettings(
      strength: 1,
      smoothingRadius: 0.5,
      maximumAutomaticScale: 2,
      samplingSafetyInsetPixels: 0
    )

    let firstPlan = try StabilizationPlanner().makePlan(
      from: analysis,
      settings: settings
    )
    let secondPlan = try StabilizationPlanner().makePlan(
      from: analysis,
      settings: settings
    )

    #expect(firstPlan == secondPlan)
    #expect(firstPlan.keyframes.count == frameCount)
    for index in [0, frameCount / 2, frameCount - 1] {
      let correction = firstPlan.keyframes[index].unzoomedTransform
      expectClose(correction.translation.x, 0, tolerance: 1e-8)
      expectClose(correction.translation.y, 0, tolerance: 1e-8)
      expectClose(correction.rotationRadians, 0, tolerance: 1e-8)
      expectClose(correction.scale, 1, tolerance: 1e-8)
    }
  }

  @Test
  func smoothingReducesHighFrequencyCameraJitter() throws {
    let cameraPositions = [0.0, 0.025, -0.02, 0.03, -0.025, 0.02, 0.0]
    let analysis = try makeTranslationAnalysis(
      times: cameraPositions.indices.map { Double($0) * 0.1 },
      cameraPositions: cameraPositions
    )

    let plan = try StabilizationPlanner().makePlan(
      from: analysis,
      settings: StabilizationSettings(
        strength: 1,
        smoothingRadius: 0.35,
        maximumAutomaticScale: 2
      )
    )
    let stabilizedPositions = zip(
      cameraPositions,
      plan.keyframes.map { Double($0.unzoomedTransform.translation.x) }
    )
    .map { cameraPosition, correction in
      cameraPosition + correction
    }

    #expect(peakToPeak(stabilizedPositions) < peakToPeak(cameraPositions) * 0.4)
  }

  @Test
  func pathBoundaryPreventsCrossSegmentInterpolation() throws {
    let first = try StabilizationMotionObservation(
      referenceTime: .zero,
      presentationTime: .zero,
      referenceToCurrentTransform: .identity,
      confidence: 1,
      pathBoundaryReason: .initialFrame
    )
    let beforeCutTime = time(0.1)
    let beforeCut = try StabilizationMotionObservation(
      referenceTime: .zero,
      presentationTime: beforeCutTime,
      referenceToCurrentTransform: try .init(
        translation: CGPoint(x: 0.02, y: 0)
      ),
      confidence: 1
    )
    let cutTime = time(0.2)
    let cut = try StabilizationMotionObservation(
      referenceTime: beforeCutTime,
      presentationTime: cutTime,
      referenceToCurrentTransform: .identity,
      confidence: 0,
      pathBoundaryReason: .trackingLoss
    )
    let analysis = try StabilizationAnalysis(
      sourceDisplaySize: CGSize(width: 1_920, height: 1_080),
      timeRange: CMTimeRange(start: .zero, duration: time(0.3)),
      observations: [first, beforeCut, cut]
    )
    let plan = try StabilizationPlanner().makePlan(
      from: analysis,
      settings: StabilizationSettings(maximumAutomaticScale: 2)
    )

    let gapSample = try plan.sample(at: time(0.15))

    #expect(gapSample.presentationTime == beforeCutTime)
    #expect(gapSample.pathSegmentIndex == 0)
  }

  @Test
  func renderAndSampleTimesMustStayInsideTheSourceRange() throws {
    let analysis = try makeTranslationAnalysis(
      times: [0, 0.1],
      cameraPositions: [0, 0.01]
    )
    let outsideTime = analysis.timeRange.end

    #expect(
      throws: StabilizationError.requestedTimeOutsideTimeRange(
        presentationTime: outsideTime,
        timeRange: analysis.timeRange
      )
    ) {
      try StabilizationPlanner().makePlan(
        from: analysis,
        renderTimes: [outsideTime]
      )
    }

    let plan = try StabilizationPlanner().makePlan(from: analysis)
    #expect(
      throws: StabilizationError.requestedTimeOutsideTimeRange(
        presentationTime: outsideTime,
        timeRange: analysis.timeRange
      )
    ) {
      try plan.sample(at: outsideTime)
    }
  }

  @Test
  func cropSolvesTheExactTranslationBound() throws {
    let sourceBounds = CGRect(x: -0.5, y: -0.28125, width: 1, height: 0.5625)
    let correction = try StabilizationSimilarityTransform(
      translation: CGPoint(x: 0.1, y: 0)
    )

    let optionalRange = try StabilizationCropPlanner.feasibleReciprocalScaleRange(
      for: correction,
      sourceBounds: sourceBounds,
      maximumScale: 2
    )
    let range = try #require(optionalRange)
    let requiredScale = 1 / range.upperBound

    expectClose(requiredScale, 1.25)
    #expect(
      StabilizationCropPlanner.isScale(
        requiredScale,
        validFor: correction,
        sourceBounds: sourceBounds
      )
    )
    #expect(
      StabilizationCropPlanner.isScale(
        1.24,
        validFor: correction,
        sourceBounds: sourceBounds
      ) == false
    )
  }

  @Test
  func cropKeepsCombinedWarpInsideTheSamplingSafetyInset() throws {
    let settings = StabilizationSettings()
    let outputBounds = CGRect(
      x: -0.5,
      y: -0.28125,
      width: 1,
      height: 0.5625
    )
    let normalizedSafetyInset = settings.samplingSafetyInsetPixels / 1_920.0
    let safeSourceBounds = outputBounds.insetBy(
      dx: normalizedSafetyInset,
      dy: normalizedSafetyInset
    )
    let correction = try StabilizationSimilarityTransform(
      translation: CGPoint(x: 0.03, y: -0.015),
      rotationRadians: 0.04,
      scale: 0.98
    )
    let optionalRange = try StabilizationCropPlanner.feasibleReciprocalScaleRange(
      for: correction,
      outputBounds: outputBounds,
      safeSourceBounds: safeSourceBounds,
      maximumScale: 2
    )
    let range = try #require(optionalRange)
    let cropScale = 1 / range.upperBound
    let sourceToOutput = try correction.followed(
      by: StabilizationSimilarityTransform(scale: cropScale)
    )
    let outputToSource = try sourceToOutput.inverted()
    let outputCorners = [
      CGPoint(x: outputBounds.minX, y: outputBounds.minY),
      CGPoint(x: outputBounds.maxX, y: outputBounds.minY),
      CGPoint(x: outputBounds.minX, y: outputBounds.maxY),
      CGPoint(x: outputBounds.maxX, y: outputBounds.maxY),
    ]

    #expect(settings.samplingSafetyInsetPixels == 2)
    #expect(cropScale > 1)
    #expect(
      StabilizationCropPlanner.isScale(
        cropScale,
        validFor: correction,
        outputBounds: outputBounds,
        safeSourceBounds: safeSourceBounds
      )
    )
    for corner in outputCorners {
      let sourcePoint = outputToSource.applying(to: corner)
      expectContained(
        sourcePoint,
        in: safeSourceBounds,
        tolerance: 1e-10
      )
    }
  }

  @Test
  func cropFailsInsteadOfExceedingTheAuthoredLimit() throws {
    let sourceBounds = CGRect(x: -0.5, y: -0.28125, width: 1, height: 0.5625)
    let correction = try StabilizationSimilarityTransform(
      translation: CGPoint(x: 0.1, y: 0)
    )

    let range = try StabilizationCropPlanner.feasibleReciprocalScaleRange(
      for: correction,
      sourceBounds: sourceBounds,
      maximumScale: 1.2
    )

    #expect(range == nil)
  }
}

private func makeTranslationAnalysis(
  times: [Double],
  cameraPositions: [Double]
) throws -> StabilizationAnalysis {
  #expect(times.count == cameraPositions.count)
  let presentationTimes = times.map(time)
  let observations = try cameraPositions.indices.map { index in
    let delta =
      index == 0
      ? 0
      : cameraPositions[index] - cameraPositions[index - 1]
    return try StabilizationMotionObservation(
      referenceTime: index == 0
        ? presentationTimes[index]
        : presentationTimes[index - 1],
      presentationTime: presentationTimes[index],
      referenceToCurrentTransform: try .init(
        translation: CGPoint(x: delta, y: 0)
      ),
      confidence: 1,
      pathBoundaryReason: index == 0 ? .initialFrame : nil
    )
  }
  return try StabilizationAnalysis(
    sourceDisplaySize: CGSize(width: 1_920, height: 1_080),
    timeRange: CMTimeRange(
      start: presentationTimes[0],
      duration: time((times.last ?? 0) - times[0] + 0.1)
    ),
    observations: observations
  )
}

private func time(_ seconds: Double) -> CMTime {
  CMTime(seconds: seconds, preferredTimescale: 60_000)
}

private func peakToPeak(_ values: [Double]) -> Double {
  (values.max() ?? 0) - (values.min() ?? 0)
}

private func expectContained(
  _ point: CGPoint,
  in bounds: CGRect,
  tolerance: CGFloat
) {
  #expect(point.x >= bounds.minX - tolerance)
  #expect(point.x <= bounds.maxX + tolerance)
  #expect(point.y >= bounds.minY - tolerance)
  #expect(point.y <= bounds.maxY + tolerance)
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
