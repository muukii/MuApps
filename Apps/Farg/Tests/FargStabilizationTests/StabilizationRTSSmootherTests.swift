//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreMedia
import Foundation
import Testing

@testable import FargStabilization

@Suite("RTS camera-path smoothing")
struct StabilizationRTSSmootherTests {

  @Test
  func irregularPTSConstantVelocityRemainsUnchanged() throws {
    let times = [0.0, 0.07, 0.19, 0.34, 0.52, 0.79]
    let samples = times.map {
      StabilizationRTSSample(
        time: $0,
        value: 0.13 + 0.08 * $0,
        confidence: 1
      )
    }

    let smoothed = try StabilizationRTSSmoother(responseTime: 0.18)
      .smooth(samples: samples)

    for (actual, expected) in zip(smoothed, samples.map(\.value)) {
      expectRTSClose(actual, expected, tolerance: 1e-10)
    }
  }

  @Test
  func futureSamplesContributeToEarlierEstimates() throws {
    let values = [0.0, 0, 0, 0.2, 0.2, 0.2]
    let samples = values.indices.map { index in
      StabilizationRTSSample(
        time: Double(index) * 0.1,
        value: values[index],
        confidence: 1
      )
    }

    let smoothed = try StabilizationRTSSmoother(responseTime: 0.18)
      .smooth(samples: samples)

    #expect(smoothed[2] > 0)
    #expect(smoothed[2] < values[3])
  }

  @Test
  func lowConfidenceOutlierHasLessInfluence() throws {
    let values = [0.0, 0, 0, 0, 0.25, 0, 0, 0, 0]
    let highConfidence = values.indices.map { index in
      StabilizationRTSSample(
        time: Double(index) * 0.1,
        value: values[index],
        confidence: 1
      )
    }
    var lowConfidence = highConfidence
    lowConfidence[4] = StabilizationRTSSample(
      time: lowConfidence[4].time,
      value: lowConfidence[4].value,
      confidence: 0.2
    )
    let smoother = StabilizationRTSSmoother(responseTime: 0.18)

    let highResult = try smoother.smooth(samples: highConfidence)
    let lowResult = try smoother.smooth(samples: lowConfidence)

    let highInfluence = highResult.map(abs).max() ?? 0
    let lowInfluence = lowResult.map(abs).max() ?? 0
    #expect(lowInfluence < highInfluence * 0.25)
  }

  @Test
  func zeroConfidenceSecondSampleDoesNotSetInitialVelocity() throws {
    let samples = [
      StabilizationRTSSample(time: 0, value: 0, confidence: 1),
      StabilizationRTSSample(time: 0.1, value: 100, confidence: 0),
      StabilizationRTSSample(time: 0.2, value: 0, confidence: 1),
      StabilizationRTSSample(time: 0.3, value: 0, confidence: 1),
    ]

    let smoothed = try StabilizationRTSSmoother(responseTime: 0.18)
      .smooth(samples: samples)

    for value in smoothed {
      expectRTSClose(value, 0, tolerance: 1e-10)
    }
  }

  @Test
  func temporalSupportKeepsSamplingRatesComparable() throws {
    let duration = 2.0
    let smoother = StabilizationRTSSmoother(responseTime: 0.18)

    func result(frameRate: Int) throws -> [Double] {
      let samples = (0...Int(duration * Double(frameRate))).map { index in
        let sampleTime = Double(index) / Double(frameRate)
        return StabilizationRTSSample(
          time: sampleTime,
          value:
            0.12 * sin(2 * .pi * 0.6 * sampleTime)
            + 0.025 * sin(2 * .pi * 9 * sampleTime),
          confidence: 1
        )
      }
      return try smoother.smooth(samples: samples)
    }

    let at30FPS = try result(frameRate: 30)
    let at60FPS = try result(frameRate: 60)
    let at120FPS = try result(frameRate: 120)

    for index in at30FPS.indices {
      expectRTSClose(at30FPS[index], at60FPS[index * 2], tolerance: 0.002)
      expectRTSClose(at30FPS[index], at120FPS[index * 4], tolerance: 0.002)
    }
  }

  @Test
  func temporalSupportKeepsVFRComparableAtSharedTimes() throws {
    let anchorTimes = (0...60).map { Double($0) / 30 }
    let extraTimes = anchorTimes.indices.dropLast().map { index in
      let interval = anchorTimes[index + 1] - anchorTimes[index]
      let fraction = index.isMultiple(of: 2) ? 0.25 : 0.7
      return anchorTimes[index] + fraction * interval
    }
    let vfrTimes = (anchorTimes + extraTimes).sorted()
    let smoother = StabilizationRTSSmoother(responseTime: 0.18)
    let uniformResult = try smoother.smooth(
      samples: makeContinuousMotionSamples(times: anchorTimes)
    )
    let vfrResult = try smoother.smooth(
      samples: makeContinuousMotionSamples(times: vfrTimes)
    )

    for (anchorIndex, anchorTime) in anchorTimes.enumerated() {
      let vfrIndex = try #require(
        vfrTimes.firstIndex { abs($0 - anchorTime) <= 1e-12 }
      )
      expectRTSClose(
        uniformResult[anchorIndex],
        vfrResult[vfrIndex],
        tolerance: 0.002
      )
    }
  }

  @Test
  func oneAndTwoSamplesRemainUnchanged() throws {
    let smoother = StabilizationRTSSmoother(responseTime: 0.18)
    let one = [StabilizationRTSSample(time: 0, value: 0.3, confidence: 1)]
    let two = [
      StabilizationRTSSample(time: 0, value: 0.3, confidence: 1),
      StabilizationRTSSample(time: 0.1, value: -0.2, confidence: 0),
    ]

    #expect(try smoother.smooth(samples: one) == one.map(\.value))
    #expect(try smoother.smooth(samples: two) == two.map(\.value))
  }

  @Test
  func invalidNumericInputsFailExplicitlyEvenForShortPaths() {
    let invalidSample = StabilizationRTSSample(
      time: 0,
      value: .nan,
      confidence: 1
    )

    #expect(throws: StabilizationError.cannotSmoothCameraPath) {
      try StabilizationRTSSmoother(responseTime: 0.18)
        .smooth(samples: [invalidSample])
    }
    #expect(throws: StabilizationError.cannotSmoothCameraPath) {
      try StabilizationRTSSmoother(responseTime: .nan)
        .smooth(samples: [])
    }
    #expect(throws: StabilizationError.cannotSmoothCameraPath) {
      try StabilizationCameraPathSmoother.smooth(
        paths: [.identity],
        observations: [],
        nominalRadius: 0.5
      )
    }
  }

  @Test
  func plannerDoesNotSmoothAcrossPathSegments() throws {
    let sharedFirstSegment = [0.0, 0.025, -0.02, 0.01]
    let firstPlan = try makeSegmentIsolationPlan(
      firstSegment: sharedFirstSegment,
      secondSegment: [0, 0.03, -0.03, 0.015]
    )
    let secondPlan = try makeSegmentIsolationPlan(
      firstSegment: sharedFirstSegment,
      secondSegment: [0, 0.12, -0.12, 0.06]
    )

    for index in 0..<sharedFirstSegment.count {
      let firstCorrection = firstPlan.keyframes[index].unzoomedTransform
      let secondCorrection = secondPlan.keyframes[index].unzoomedTransform
      expectRTSClose(
        Double(firstCorrection.translation.x),
        Double(secondCorrection.translation.x),
        tolerance: 1e-12
      )
    }
    #expect(
      abs(Double(firstPlan.keyframes[1].unzoomedTransform.translation.x)) > 1e-6
    )
  }

  @Test
  func adapterPreservesConstantVelocityAcrossEverySimilarityChannel() throws {
    let seconds = [0.0, 0.07, 0.19, 0.34, 0.52, 0.79]
    let paths = try seconds.map { time in
      try StabilizationSimilarityTransform(
        translation: CGPoint(x: 0.08 * time, y: -0.03 * time),
        rotationRadians: 0.04 * time,
        scale: exp(0.02 * time)
      )
    }
    let observations = try seconds.indices.map { index in
      let presentationTime = rtsTime(seconds[index])
      return try StabilizationMotionObservation(
        referenceTime: index == 0 ? presentationTime : rtsTime(seconds[index - 1]),
        presentationTime: presentationTime,
        referenceToCurrentTransform: .identity,
        confidence: 1,
        pathBoundaryReason: index == 0 ? .initialFrame : nil
      )
    }

    let smoothed = try StabilizationCameraPathSmoother.smooth(
      paths: paths,
      observations: observations,
      nominalRadius: 0.5
    )

    for (actual, expected) in zip(smoothed, paths) {
      expectRTSClose(
        Double(actual.translation.x),
        Double(expected.translation.x),
        tolerance: 1e-10
      )
      expectRTSClose(
        Double(actual.translation.y),
        Double(expected.translation.y),
        tolerance: 1e-10
      )
      expectRTSClose(
        actual.rotationRadians,
        expected.rotationRadians,
        tolerance: 1e-10
      )
      expectRTSClose(actual.scale, expected.scale, tolerance: 1e-10)
    }
  }

  @Test
  func adapterAppliesTheSameImpulseResponseWithoutChannelLeakage() throws {
    let seconds = (0..<9).map { Double($0) * 0.1 }
    let paths = try seconds.indices.map { index in
      let impulse = index == 4 ? 0.02 : 0
      return try StabilizationSimilarityTransform(
        translation: CGPoint(x: impulse, y: 2 * impulse),
        rotationRadians: 3 * impulse,
        scale: exp(4 * impulse)
      )
    }
    let observations = try makeRTSObservations(seconds: seconds)

    let smoothed = try StabilizationCameraPathSmoother.smooth(
      paths: paths,
      observations: observations,
      nominalRadius: 0.5
    )
    let translationX = smoothed.map { Double($0.translation.x) }

    #expect(translationX.map(abs).max() ?? 0 > 1e-6)
    for (index, transform) in smoothed.enumerated() {
      expectRTSClose(
        Double(transform.translation.y) / 2,
        translationX[index],
        tolerance: 1e-10
      )
      expectRTSClose(
        transform.rotationRadians / 3,
        translationX[index],
        tolerance: 1e-10
      )
      expectRTSClose(
        log(transform.scale) / 4,
        translationX[index],
        tolerance: 1e-10
      )
    }
  }

  @Test
  func cancellationStopsALargeSmoothingPass() async throws {
    let samples = (0..<100_000).map { index in
      StabilizationRTSSample(
        time: Double(index) / 120,
        value: sin(Double(index) * 0.1),
        confidence: 1
      )
    }
    let smoother = StabilizationRTSSmoother(responseTime: 0.18)
    let (gate, continuation) = AsyncStream<Void>.makeStream()
    let task = Task.detached {
      for await _ in gate.prefix(1) {}
      return try smoother.smooth(samples: samples)
    }

    task.cancel()
    continuation.yield(())
    continuation.finish()

    await #expect(throws: CancellationError.self) {
      try await task.value
    }
  }
}

private func rtsTime(_ seconds: Double) -> CMTime {
  CMTime(seconds: seconds, preferredTimescale: 1_000_000)
}

private func makeContinuousMotionSamples(
  times: [TimeInterval]
) -> [StabilizationRTSSample] {
  times.map { sampleTime in
    StabilizationRTSSample(
      time: sampleTime,
      value:
        0.12 * sin(2 * .pi * 0.6 * sampleTime)
        + 0.025 * sin(2 * .pi * 9 * sampleTime),
      confidence: 1
    )
  }
}

private func makeRTSObservations(
  seconds: [TimeInterval]
) throws -> [StabilizationMotionObservation] {
  try seconds.indices.map { index in
    let presentationTime = rtsTime(seconds[index])
    return try StabilizationMotionObservation(
      referenceTime: index == 0 ? presentationTime : rtsTime(seconds[index - 1]),
      presentationTime: presentationTime,
      referenceToCurrentTransform: .identity,
      confidence: 1,
      pathBoundaryReason: index == 0 ? .initialFrame : nil
    )
  }
}

private func makeSegmentIsolationPlan(
  firstSegment: [Double],
  secondSegment: [Double]
) throws -> StabilizationPlan {
  let positions = firstSegment + secondSegment
  let presentationTimes = positions.indices.map { rtsTime(Double($0) * 0.1) }
  let observations = try positions.indices.map { index in
    let startsFirstSegment = index == 0
    let startsSecondSegment = index == firstSegment.count
    let referenceTime: CMTime
    if startsFirstSegment {
      referenceTime = presentationTimes[index]
    } else {
      referenceTime = presentationTimes[index - 1]
    }
    let translation: Double
    if startsFirstSegment || startsSecondSegment {
      translation = 0
    } else {
      translation = positions[index] - positions[index - 1]
    }
    return try StabilizationMotionObservation(
      referenceTime: referenceTime,
      presentationTime: presentationTimes[index],
      referenceToCurrentTransform: try StabilizationSimilarityTransform(
        translation: CGPoint(x: translation, y: 0)
      ),
      confidence: startsSecondSegment ? 0 : 1,
      pathBoundaryReason:
        startsFirstSegment ? .initialFrame : startsSecondSegment ? .trackingLoss : nil
    )
  }
  let analysis = try StabilizationAnalysis(
    sourceDisplaySize: CGSize(width: 1_920, height: 1_080),
    timeRange: CMTimeRange(
      start: .zero,
      duration: rtsTime(Double(positions.count) * 0.1)
    ),
    observations: observations
  )
  return try StabilizationPlanner().makePlan(
    from: analysis,
    settings: StabilizationSettings(
      strength: 1,
      smoothingRadius: 0.5,
      maximumAutomaticScale: 10,
      samplingSafetyInsetPixels: 0
    )
  )
}

private func expectRTSClose(
  _ actual: Double,
  _ expected: Double,
  tolerance: Double
) {
  #expect(abs(actual - expected) <= tolerance)
}
