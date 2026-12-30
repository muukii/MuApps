//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreMedia
import Testing

@testable import FargStabilization

@Suite("Stabilization analysis contract")
struct StabilizationAnalysisTests {

  @Test
  func validAnalysisAllowsLooseReferenceLinkageAtAPathReset() throws {
    let first = try observation(
      referenceTime: time(0),
      presentationTime: time(0),
      pathBoundaryReason: .initialFrame
    )
    let continued = try observation(
      referenceTime: time(0),
      presentationTime: time(0.1)
    )
    let reset = try observation(
      referenceTime: time(0),
      presentationTime: time(0.2),
      pathBoundaryReason: .trackingLoss
    )

    let analysis = try makeAnalysis(observations: [first, continued, reset])

    #expect(analysis.observations == [first, continued, reset])
  }

  @Test
  func referenceTimeMustBeInsideTheAnalysisTimeRange() throws {
    let first = try observation(
      referenceTime: time(0),
      presentationTime: time(0),
      pathBoundaryReason: .initialFrame
    )
    let referenceTime = time(-0.1)
    let continued = try observation(
      referenceTime: referenceTime,
      presentationTime: time(0.1)
    )

    #expect(
      throws: StabilizationError.observationReferenceTimeOutsideTimeRange(
        referenceTime: referenceTime,
        timeRange: analysisTimeRange
      )
    ) {
      try makeAnalysis(observations: [first, continued])
    }
  }

  @Test
  func presentationTimeMustBeInsideTheHalfOpenAnalysisTimeRange() throws {
    let first = try observation(
      referenceTime: time(0),
      presentationTime: time(0),
      pathBoundaryReason: .initialFrame
    )
    let presentationTime = analysisTimeRange.end
    let reset = try observation(
      referenceTime: time(0),
      presentationTime: presentationTime,
      pathBoundaryReason: .trackingLoss
    )

    #expect(
      throws: StabilizationError.observationPresentationTimeOutsideTimeRange(
        presentationTime: presentationTime,
        timeRange: analysisTimeRange
      )
    ) {
      try makeAnalysis(observations: [first, reset])
    }
  }

  @Test
  func firstObservationMustReferenceItsOwnPresentationTime() throws {
    let referenceTime = time(0.1)
    let presentationTime = time(0)
    let first = try observation(
      referenceTime: referenceTime,
      presentationTime: presentationTime,
      pathBoundaryReason: .initialFrame
    )

    #expect(
      throws: StabilizationError.initialObservationTimesDiffer(
        referenceTime: referenceTime,
        presentationTime: presentationTime
      )
    ) {
      try makeAnalysis(observations: [first])
    }
  }

  @Test
  func continuedPathMustReferenceThePrecedingObservation() throws {
    let first = try observation(
      referenceTime: time(0),
      presentationTime: time(0),
      pathBoundaryReason: .initialFrame
    )
    let actualReferenceTime = time(0.05)
    let presentationTime = time(0.1)
    let nonAdjacent = try observation(
      referenceTime: actualReferenceTime,
      presentationTime: presentationTime
    )

    #expect(
      throws: StabilizationError.nonAdjacentObservationReferenceTime(
        expected: first.presentationTime,
        actual: actualReferenceTime,
        presentationTime: presentationTime
      )
    ) {
      try makeAnalysis(observations: [first, nonAdjacent])
    }
  }

  @Test
  func firstObservationMustBeginAPathSegment() throws {
    let first = try observation(
      referenceTime: time(0),
      presentationTime: time(0)
    )
    let trackingReset = try observation(
      referenceTime: time(0),
      presentationTime: time(0),
      pathBoundaryReason: .trackingLoss
    )

    #expect(throws: StabilizationError.missingInitialPathSegment) {
      try makeAnalysis(observations: [first])
    }
    #expect(throws: StabilizationError.missingInitialPathSegment) {
      try makeAnalysis(observations: [trackingReset])
    }
  }

  @Test
  func initialFrameReasonCannotRepeatLaterInTheAnalysis() throws {
    let first = try observation(
      referenceTime: time(0),
      presentationTime: time(0),
      pathBoundaryReason: .initialFrame
    )
    let repeatedTime = time(0.1)
    let repeated = try observation(
      referenceTime: time(0),
      presentationTime: repeatedTime,
      pathBoundaryReason: .initialFrame
    )

    #expect(
      throws: StabilizationError.repeatedInitialFrameBoundary(
        presentationTime: repeatedTime
      )
    ) {
      try makeAnalysis(observations: [first, repeated])
    }
  }
}

private let analysisTimeRange = CMTimeRange(
  start: .zero,
  duration: CMTime(value: 1, timescale: 1)
)

private func makeAnalysis(
  observations: [StabilizationMotionObservation]
) throws -> StabilizationAnalysis {
  try StabilizationAnalysis(
    sourceDisplaySize: CGSize(width: 1_920, height: 1_080),
    timeRange: analysisTimeRange,
    observations: observations
  )
}

private func observation(
  referenceTime: CMTime,
  presentationTime: CMTime,
  pathBoundaryReason: StabilizationPathBoundaryReason? = nil
) throws -> StabilizationMotionObservation {
  try StabilizationMotionObservation(
    referenceTime: referenceTime,
    presentationTime: presentationTime,
    referenceToCurrentTransform: .identity,
    confidence: 1,
    pathBoundaryReason: pathBoundaryReason
  )
}

private func time(_ seconds: Double) -> CMTime {
  CMTime(seconds: seconds, preferredTimescale: 60_000)
}
