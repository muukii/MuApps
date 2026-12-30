import Foundation
import JournalVault
import SwiftUI
import TypedIdentifier

/// Stable anchors emitted by the Reply source card and its Replying indicator.
///
/// The thread deliberately reads these values through a shared coordinate
/// space instead of publishing geometry into composer state. A Reply's storage
/// destination remains independent from whether its card is currently realized
/// by the lazy list.
enum CreationReplyConnectorAnchor: Hashable {
  case indicator
  case target
}

/// Collects the layout anchors needed to draw the Reply thread relationship.
struct CreationReplyConnectorAnchorPreferenceKey: PreferenceKey {
  static let defaultValue: [CreationReplyConnectorAnchor: Anchor<CGRect>] = [:]

  static func reduce(
    value: inout [CreationReplyConnectorAnchor: Anchor<CGRect>],
    nextValue: () -> [CreationReplyConnectorAnchor: Anchor<CGRect>]
  ) {
    value.merge(nextValue(), uniquingKeysWith: { _, next in next })
  }
}

/// Names the common layout coordinate space shared by Home and its Replying
/// indicator.
enum CreationReplyConnectorCoordinateSpace {
  static let name = "CreationReplyConnectorCoordinateSpace"
}

/// Draws the non-interactive thread from the Replying indicator to a Reply.
///
/// A thread exists only while both endpoints are materialized. In particular,
/// this avoids inventing a destination position for a selected row that has
/// been virtualized out of Home's lazy list.
struct CreationReplyThread: View {

  let targetFrame: CGRect
  let indicatorFrame: CGRect

  @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
  @State private var entranceStartedAt = Date.now
  @State private var hasFinishedEntrance = false
  @State private var simulation = CreationReplyThreadSimulation()

  private var geometry: CreationReplyThreadGeometry {
    .init(targetFrame: targetFrame, indicatorFrame: indicatorFrame)
  }

  private var isTimelinePaused: Bool {
    accessibilityReduceMotion || (hasFinishedEntrance && simulation.isSettled)
  }

  var body: some View {
    TimelineView(
      .animation(minimumInterval: 1 / 60, paused: isTimelinePaused)
    ) { timeline in
      let points =
        if accessibilityReduceMotion {
          CreationReplyThreadSimulation.restingPoints(
            knot: geometry.knot,
            target: geometry.target
          )
        } else {
          simulation.renderedPoints(
            knot: geometry.knot,
            target: geometry.target
          )
        }
      let entranceProgress =
        if accessibilityReduceMotion {
          CGFloat(1)
        } else {
          CreationReplyThreadEntranceMotion.progress(
            after: timeline.date.timeIntervalSince(entranceStartedAt)
          )
        }

      CreationReplyThreadShape(points: points)
        .trim(from: 0, to: entranceProgress)
        .stroke(
          .tint.opacity(0.82),
          style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
        )
        .onChange(of: timeline.date, initial: true) { _, date in
          guard accessibilityReduceMotion == false else {
            return
          }

          simulation.advance(
            to: date,
            knot: geometry.knot,
            target: geometry.target
          )
          if hasFinishedEntrance == false,
            date.timeIntervalSince(entranceStartedAt)
              >= CreationReplyThreadEntranceMotion.duration
          {
            hasFinishedEntrance = true
          }
        }
    }
    .overlay {
      ZStack {
        CreationReplyThreadKnot(position: geometry.knot)
        CreationReplyThreadKnot(position: geometry.target)
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
    .onChange(of: geometry) { _, geometry in
      guard accessibilityReduceMotion == false else {
        return
      }
      simulation.moveEndpoints(
        knot: geometry.knot,
        target: geometry.target
      )
    }
    .onChange(of: accessibilityReduceMotion) { _, reducesMotion in
      if reducesMotion == false {
        simulation.reset(
          knot: geometry.knot,
          target: geometry.target
        )
      }
    }
  }
}

/// Marks one live end of the presentation-only Reply thread.
private struct CreationReplyThreadKnot: View {

  let position: CGPoint

  var body: some View {
    ZStack {
      // Keep the tint core legible when a Card's text or artwork crosses its
      // geometric center.
      Circle()
        .fill(.background)
        .frame(width: 10, height: 10)

      Circle()
        .fill(.tint)
        .frame(width: 6, height: 6)
    }
    .position(position)
  }
}

/// Defines the bounded draw response layered over the gravity-driven thread.
///
/// The rope can keep settling after the draw completes, but entrance progress
/// itself remains finite and never enters composer, list, or Reply state.
struct CreationReplyThreadEntranceMotion {

  /// The duration over which the thread is visibly tied from knot to Card.
  nonisolated static let duration: TimeInterval = 0.58

  private nonisolated static let damping: Double = 7.6

  /// Returns a normalized critically damped step response for an elapsed time.
  ///
  /// The zero initial velocity makes the line feel pulled from its knot rather
  /// than simply faded or eased into place. Progress is normalized at the
  /// finite schedule boundary so the final rendered path is exactly complete.
  nonisolated static func progress(after elapsed: TimeInterval) -> CGFloat {
    guard elapsed > 0 else {
      return 0
    }
    guard elapsed < duration else {
      return 1
    }

    let normalizedElapsed = elapsed / duration
    let response = criticallyDampedResponse(at: normalizedElapsed)
    let settledResponse = criticallyDampedResponse(at: 1)
    return CGFloat(min(max(response / settledResponse, 0), 1))
  }

  private nonisolated static func criticallyDampedResponse(at normalizedElapsed: Double) -> Double {
    let time = damping * normalizedElapsed
    return 1 - (1 + time) * exp(-time)
  }
}

/// Resolves the visible knot and the selected Card's center from live layout.
///
/// Geometry stays in the presentation layer: it never becomes reply state or a
/// substitute for the selected Card identity stored by the composer.
private struct CreationReplyThreadGeometry: Equatable {

  let knot: CGPoint
  let target: CGPoint

  init(targetFrame: CGRect, indicatorFrame: CGRect) {
    knot = CGPoint(x: indicatorFrame.maxX - 8, y: indicatorFrame.midY)
    // The thread always belongs to the selected Card itself, not to the
    // nearest viewport edge. Keeping this endpoint at the Card center also
    // prevents scrolling past the row from flipping the thread to an upward
    // proxy path.
    target = CGPoint(x: targetFrame.midX, y: targetFrame.midY)
  }

}

/// Smooths the simulated rope particles into one continuous thread path.
private struct CreationReplyThreadShape: Shape {

  let points: [CGPoint]

  nonisolated func path(in rect: CGRect) -> Path {
    var path = Path()
    guard let first = points.first else {
      return path
    }

    path.move(to: first)
    guard points.count > 2 else {
      if let last = points.last {
        path.addLine(to: last)
      }
      return path
    }

    for index in 1..<(points.count - 1) {
      let control = points[index]
      let next = points[index + 1]
      let midpoint = CGPoint(
        x: (control.x + next.x) / 2,
        y: (control.y + next.y) / 2
      )
      path.addQuadCurve(to: midpoint, control: control)
    }

    if let last = points.last {
      path.addQuadCurve(to: last, control: points[points.count - 2])
    }
    return path
  }
}

/// The matched-geometry marker around the selected Reply placement.
///
/// Home derives one current edge from the selected Card, then uses that edge
/// only as row-local matched-geometry identity.
struct CreationReplyTargetOutline: View {

  let edgeID: JournalVault.CardEdge.TypedID
  let namespace: Namespace.ID

  var body: some View {
    RoundedRectangle(cornerRadius: 24, style: .continuous)
      .stroke(
        .tint.opacity(0.86),
        style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
      )
      .matchedGeometryEffect(id: edgeID, in: namespace, isSource: false)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

#Preview("Reply Thread Playground") {
  CreationReplyThreadPreview()
}

/// Interactive, source-local fixture for exploring Reply-thread geometry.
///
/// The two boxes are intentionally abstract. Dragging either one changes only
/// Preview-local geometry while exercising the same gravity-driven thread used
/// by production.
@MainActor
private struct CreationReplyThreadPreview: View {

  private static let canvasSize = CGSize(width: 390, height: 600)
  private static let targetSize = CGSize(width: 168, height: 104)
  private static let sourceSize = CGSize(width: 112, height: 68)

  @State private var targetCenter = CGPoint(x: 120, y: 140)
  @State private var sourceCenter = CGPoint(x: 266, y: 438)

  var body: some View {
    ZStack {
      Rectangle()
        .fill(.background)

      CreationReplyThreadPreviewBox(
        marker: "A",
        accessibilityName: "Target box",
        size: Self.targetSize,
        canvasSize: Self.canvasSize,
        center: $targetCenter
      )

      CreationReplyThreadPreviewBox(
        marker: "B",
        accessibilityName: "Thread origin box",
        size: Self.sourceSize,
        canvasSize: Self.canvasSize,
        center: $sourceCenter
      )

      CreationReplyThread(
        targetFrame: Self.frame(center: targetCenter, size: Self.targetSize),
        indicatorFrame: Self.frame(center: sourceCenter, size: Self.sourceSize)
      )
      .frame(width: Self.canvasSize.width, height: Self.canvasSize.height)
    }
    .frame(width: Self.canvasSize.width, height: Self.canvasSize.height)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.background)
  }

  private static func frame(center: CGPoint, size: CGSize) -> CGRect {
    CGRect(
      x: center.x - size.width / 2,
      y: center.y - size.height / 2,
      width: size.width,
      height: size.height
    )
  }
}

/// A presentation-only Verlet rope pinned to the live Reply endpoints.
///
/// The rope owns no Reply identity and is intentionally a value. Gravity,
/// velocity, and numerical settling disappear whenever SwiftUI removes the
/// corresponding `CreationReplyThread`.
nonisolated struct CreationReplyThreadSimulation {

  private static let pointCount = 22
  private static let gravity: CGFloat = 900
  private static let velocityDamping: CGFloat = 0.985
  private static let maximumParticleSpeed: CGFloat = 720
  private static let slackMultiplier: CGFloat = 1.12
  private static let minimumSlack: CGFloat = 36
  private static let stretchedSlack: CGFloat = 8
  private static let constraintIterations = 10
  private static let maximumFrameDuration: TimeInterval = 1 / 30
  private static let preferredStepDuration: TimeInterval = 1 / 120
  private static let settledDisplacementThreshold: CGFloat = 0.16
  private static let settledFrameRequirement = 12
  private static let endpointMovementThreshold: CGFloat = 0.01

  private(set) var points: [CGPoint] = []
  private(set) var isSettled = false
  private var previousPoints: [CGPoint] = []
  private var restingLength: CGFloat = 0
  private var previousDate: Date?
  private var previousKnot: CGPoint?
  private var previousTarget: CGPoint?
  private var settledFrameCount = 0

  /// Advances gravity using bounded substeps and updates the settled state.
  mutating func advance(to date: Date, knot: CGPoint, target: CGPoint) {
    guard points.count == Self.pointCount else {
      reset(knot: knot, target: target)
      previousDate = date
      return
    }

    let frameStartPoints = points
    if transportRope(to: knot, target: target) {
      markAsMoving()
    }

    guard let previousDate else {
      self.previousDate = date
      pinEndpoints(knot: knot, target: target)
      return
    }

    self.previousDate = date
    let elapsed = date.timeIntervalSince(previousDate)
    guard elapsed.isFinite, elapsed > 0 else {
      pinEndpoints(knot: knot, target: target)
      return
    }

    let frameDuration = min(elapsed, Self.maximumFrameDuration)
    let stepCount = max(
      1,
      Int(ceil(frameDuration / Self.preferredStepDuration))
    )
    let stepDuration = CGFloat(frameDuration / Double(stepCount))

    for _ in 0..<stepCount {
      integrate(stepDuration: stepDuration, knot: knot, target: target)
    }
    updateSettledState(comparedTo: frameStartPoints)
  }

  /// Transports a settled rope with live layout anchors and wakes its clock.
  mutating func moveEndpoints(knot: CGPoint, target: CGPoint) {
    guard points.count == Self.pointCount else {
      reset(knot: knot, target: target)
      return
    }

    let wasSettled = isSettled
    guard transportRope(to: knot, target: target) else {
      return
    }

    markAsMoving()
    if wasSettled {
      previousDate = nil
    }
  }

  /// Starts a new rope from a taut line so gravity supplies its first motion.
  mutating func reset(knot: CGPoint, target: CGPoint) {
    points = Self.straightPoints(knot: knot, target: target)
    previousPoints = points
    let endpointDistance = Self.distance(from: knot, to: target)
    restingLength = max(
      endpointDistance * Self.slackMultiplier,
      endpointDistance + Self.minimumSlack
    )
    previousDate = nil
    previousKnot = knot
    previousTarget = target
    markAsMoving()
  }

  /// Returns the current rope while pinning rendered endpoints exactly.
  func renderedPoints(knot: CGPoint, target: CGPoint) -> [CGPoint] {
    var rendered = points
    if rendered.count != Self.pointCount {
      rendered = Self.straightPoints(knot: knot, target: target)
    }
    rendered[0] = knot
    rendered[rendered.count - 1] = target
    return rendered
  }

  /// Returns a gravity-shaped resting path without time-driven motion.
  static func restingPoints(knot: CGPoint, target: CGPoint) -> [CGPoint] {
    let endpointDistance = distance(from: knot, to: target)
    let sag = min(max(endpointDistance * 0.2, 36), 110)
    return (0..<pointCount).map { index in
      let progress = CGFloat(index) / CGFloat(pointCount - 1)
      return CGPoint(
        x: knot.x + (target.x - knot.x) * progress,
        y: knot.y + (target.y - knot.y) * progress + sin(.pi * progress) * sag
      )
    }
  }

  private mutating func integrate(
    stepDuration: CGFloat,
    knot: CGPoint,
    target: CGPoint
  ) {
    let lastIndex = points.count - 1
    pinEndpoints(knot: knot, target: target)

    for index in 1..<lastIndex {
      let current = points[index]
      let previous = previousPoints[index]
      let rawVelocity = CGPoint(
        x: (current.x - previous.x) * Self.velocityDamping,
        y: (current.y - previous.y) * Self.velocityDamping
      )
      let rawSpeed = sqrt(
        rawVelocity.x * rawVelocity.x + rawVelocity.y * rawVelocity.y
      )
      let maximumStepDistance = Self.maximumParticleSpeed * stepDuration
      let velocityScale: CGFloat
      if rawSpeed > maximumStepDistance {
        velocityScale = maximumStepDistance / rawSpeed
      } else {
        velocityScale = 1
      }
      let velocity = CGPoint(
        x: rawVelocity.x * velocityScale,
        y: rawVelocity.y * velocityScale
      )
      previousPoints[index] = current
      points[index] = CGPoint(
        x: current.x + velocity.x,
        y: current.y + velocity.y + Self.gravity * stepDuration * stepDuration
      )
    }

    let endpointDistance = Self.distance(from: knot, to: target)
    let effectiveLength = max(restingLength, endpointDistance + Self.stretchedSlack)
    let segmentLength = effectiveLength / CGFloat(lastIndex)

    for _ in 0..<Self.constraintIterations {
      for index in 0..<lastIndex {
        satisfyConstraint(
          from: index,
          to: index + 1,
          segmentLength: segmentLength
        )
      }
      pinEndpoints(knot: knot, target: target)
    }
  }

  private mutating func satisfyConstraint(
    from firstIndex: Int,
    to secondIndex: Int,
    segmentLength: CGFloat
  ) {
    let first = points[firstIndex]
    let second = points[secondIndex]
    let delta = CGPoint(x: second.x - first.x, y: second.y - first.y)
    let currentLength = max(sqrt(delta.x * delta.x + delta.y * delta.y), 0.0001)
    let correctionScale = (currentLength - segmentLength) / currentLength
    let correction = CGPoint(
      x: delta.x * correctionScale,
      y: delta.y * correctionScale
    )
    let lastIndex = points.count - 1

    if firstIndex == 0 {
      points[secondIndex] = CGPoint(
        x: second.x - correction.x,
        y: second.y - correction.y
      )
    } else if secondIndex == lastIndex {
      points[firstIndex] = CGPoint(
        x: first.x + correction.x,
        y: first.y + correction.y
      )
    } else {
      points[firstIndex] = CGPoint(
        x: first.x + correction.x * 0.5,
        y: first.y + correction.y * 0.5
      )
      points[secondIndex] = CGPoint(
        x: second.x - correction.x * 0.5,
        y: second.y - correction.y * 0.5
      )
    }
  }

  /// Moves every particle with its proportional endpoint displacement.
  ///
  /// Updating current and previous positions together prevents a Card's scroll
  /// delta from being misread as rope velocity and producing a release whip.
  private mutating func transportRope(to knot: CGPoint, target: CGPoint) -> Bool {
    guard let previousKnot, let previousTarget else {
      self.previousKnot = knot
      self.previousTarget = target
      pinEndpoints(knot: knot, target: target)
      return false
    }

    let lastIndex = points.count - 1
    let knotDelta = CGPoint(
      x: knot.x - previousKnot.x,
      y: knot.y - previousKnot.y
    )
    let targetDelta = CGPoint(
      x: target.x - previousTarget.x,
      y: target.y - previousTarget.y
    )

    for index in 1..<lastIndex {
      let progress = CGFloat(index) / CGFloat(lastIndex)
      let delta = CGPoint(
        x: knotDelta.x + (targetDelta.x - knotDelta.x) * progress,
        y: knotDelta.y + (targetDelta.y - knotDelta.y) * progress
      )
      points[index].x += delta.x
      points[index].y += delta.y
      previousPoints[index].x += delta.x
      previousPoints[index].y += delta.y
    }

    self.previousKnot = knot
    self.previousTarget = target
    pinEndpoints(knot: knot, target: target)

    return
      Self.distance(from: .zero, to: knotDelta) > Self.endpointMovementThreshold
      || Self.distance(from: .zero, to: targetDelta) > Self.endpointMovementThreshold
  }

  private mutating func pinEndpoints(knot: CGPoint, target: CGPoint) {
    let lastIndex = points.count - 1
    points[0] = knot
    previousPoints[0] = knot
    points[lastIndex] = target
    previousPoints[lastIndex] = target
  }

  private mutating func updateSettledState(comparedTo frameStartPoints: [CGPoint]) {
    let maximumDisplacement =
      zip(points, frameStartPoints)
      .map { Self.distance(from: $0, to: $1) }
      .max() ?? 0

    guard maximumDisplacement <= Self.settledDisplacementThreshold else {
      markAsMoving()
      return
    }

    settledFrameCount += 1
    guard settledFrameCount >= Self.settledFrameRequirement else {
      return
    }

    isSettled = true
    previousPoints = points
  }

  private mutating func markAsMoving() {
    isSettled = false
    settledFrameCount = 0
  }

  private static func straightPoints(knot: CGPoint, target: CGPoint) -> [CGPoint] {
    (0..<pointCount).map { index in
      let progress = CGFloat(index) / CGFloat(pointCount - 1)
      return CGPoint(
        x: knot.x + (target.x - knot.x) * progress,
        y: knot.y + (target.y - knot.y) * progress
      )
    }
  }

  private static func distance(from first: CGPoint, to second: CGPoint) -> CGFloat {
    let deltaX = second.x - first.x
    let deltaY = second.y - first.y
    return sqrt(deltaX * deltaX + deltaY * deltaY)
  }
}

/// A bounded drag target representing one endpoint in the thread playground.
@MainActor
private struct CreationReplyThreadPreviewBox: View {

  let marker: String
  let accessibilityName: String
  let size: CGSize
  let canvasSize: CGSize
  @Binding var center: CGPoint

  @State private var dragOrigin: CGPoint?

  var body: some View {
    RoundedRectangle(cornerRadius: 20, style: .continuous)
      .fill(.tint.opacity(0.08))
      .overlay {
        Text(verbatim: marker)
          .font(.title3.monospaced().weight(.semibold))
          .foregroundStyle(.tint)
      }
      .overlay {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
          .stroke(.tint.opacity(0.55), lineWidth: 1.5)
      }
      .frame(width: size.width, height: size.height)
      .contentShape(.rect(cornerRadius: 20, style: .continuous))
      .position(center)
      .gesture(
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
          .onChanged { value in
            let origin = dragOrigin ?? center
            if dragOrigin == nil {
              dragOrigin = origin
            }
            center = draggedCenter(from: origin, translation: value.translation)
          }
          .onEnded { value in
            let origin = dragOrigin ?? center
            center = draggedCenter(from: origin, translation: value.translation)
            dragOrigin = nil
          }
      )
      .accessibilityLabel(Text(verbatim: accessibilityName))
      .accessibilityHint(Text(verbatim: "Drag to move this box"))
      .accessibilityIdentifier("reply-thread-preview-\(marker)")
  }

  private func draggedCenter(from origin: CGPoint, translation: CGSize) -> CGPoint {
    clampedCenter(
      CGPoint(
        x: origin.x + translation.width,
        y: origin.y + translation.height
      )
    )
  }

  /// Keeps the complete box visible and available for another drag.
  private func clampedCenter(_ proposedCenter: CGPoint) -> CGPoint {
    CGPoint(
      x: min(max(proposedCenter.x, size.width / 2), canvasSize.width - size.width / 2),
      y: min(max(proposedCenter.y, size.height / 2), canvasSize.height - size.height / 2)
    )
  }
}
