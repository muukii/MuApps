import Foundation
import Testing

@testable import Tinycurve

/// Verifies the presentation-only rope independently from SwiftUI timing.
@Suite("Creation Reply thread gravity simulation")
struct CreationReplyThreadSimulationTests {

  @Test("Gravity sags the rope while both endpoints stay pinned")
  func settlesBelowTheStraightEndpointLine() {
    let knot = CGPoint(x: 314, y: 438)
    let target = CGPoint(x: 120, y: 140)
    let start = Date(timeIntervalSinceReferenceDate: 1_000)
    var simulation = CreationReplyThreadSimulation()

    let settledFrame = settle(
      simulation: &simulation,
      startingAt: start,
      knot: knot,
      target: target
    )
    let points = simulation.renderedPoints(knot: knot, target: target)
    let middleIndex = points.count / 2
    let middleProgress = CGFloat(middleIndex) / CGFloat(points.count - 1)
    let straightMiddleY = knot.y + (target.y - knot.y) * middleProgress

    #expect(settledFrame < 300)
    #expect(simulation.isSettled)
    #expect(points.first == knot)
    #expect(points.last == target)
    #expect(points[middleIndex].y > straightMiddleY + 20)
    #expect(points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
  }

  @Test("A large endpoint move wakes and resettles without a foldback")
  func transportsEndpointMotionWithoutWhipping() {
    let knot = CGPoint(x: 314, y: 438)
    let initialTarget = CGPoint(x: 120, y: 140)
    let movedTarget = CGPoint(x: 120, y: 410)
    let start = Date(timeIntervalSinceReferenceDate: 2_000)
    var simulation = CreationReplyThreadSimulation()
    let initialSettledFrame = settle(
      simulation: &simulation,
      startingAt: start,
      knot: knot,
      target: initialTarget
    )

    simulation.moveEndpoints(knot: knot, target: movedTarget)
    #expect(simulation.isSettled == false)

    let movedStart = start.addingTimeInterval(
      Double(initialSettledFrame + 1) / 60
    )
    simulation.advance(to: movedStart, knot: knot, target: movedTarget)

    var pointsAfterOneSecond: [CGPoint] = []
    var movedSettledFrame = 300
    for frame in 1...300 {
      simulation.advance(
        to: movedStart.addingTimeInterval(Double(frame) / 60),
        knot: knot,
        target: movedTarget
      )
      if frame == 60 {
        pointsAfterOneSecond = simulation.renderedPoints(
          knot: knot,
          target: movedTarget
        )
      }
      if simulation.isSettled {
        movedSettledFrame = frame
        break
      }
    }

    var hasHorizontalFoldback = false
    for pair in zip(pointsAfterOneSecond, pointsAfterOneSecond.dropFirst()) {
      if pair.0.x < pair.1.x - 0.5 {
        hasHorizontalFoldback = true
      }
    }
    let settledPoints = simulation.renderedPoints(
      knot: knot,
      target: movedTarget
    )
    let maximumY = pointsAfterOneSecond.map(\.y).max() ?? .infinity

    #expect(pointsAfterOneSecond.isEmpty == false)
    #expect(hasHorizontalFoldback == false)
    #expect(maximumY < max(knot.y, movedTarget.y) + 180)
    #expect(movedSettledFrame < 300)
    #expect(simulation.isSettled)
    #expect(settledPoints.first == knot)
    #expect(settledPoints.last == movedTarget)
  }

  @Test("Reduced Motion uses a static downward sag")
  func createsStaticRestingPoints() {
    let knot = CGPoint(x: 280, y: 420)
    let target = CGPoint(x: 120, y: 180)
    let points = CreationReplyThreadSimulation.restingPoints(
      knot: knot,
      target: target
    )
    let middleIndex = points.count / 2
    let middleProgress = CGFloat(middleIndex) / CGFloat(points.count - 1)
    let straightMiddleY = knot.y + (target.y - knot.y) * middleProgress

    #expect(points.first == knot)
    #expect(points.last == target)
    #expect(points[middleIndex].y > straightMiddleY)
  }

  private func settle(
    simulation: inout CreationReplyThreadSimulation,
    startingAt start: Date,
    knot: CGPoint,
    target: CGPoint
  ) -> Int {
    simulation.advance(to: start, knot: knot, target: target)
    for frame in 1...300 {
      simulation.advance(
        to: start.addingTimeInterval(Double(frame) / 60),
        knot: knot,
        target: target
      )
      if simulation.isSettled {
        return frame
      }
    }
    return 300
  }
}
