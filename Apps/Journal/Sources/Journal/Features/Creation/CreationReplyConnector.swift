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
  @State private var sway: CGFloat

  init(targetFrame: CGRect, indicatorFrame: CGRect) {
    self.targetFrame = targetFrame
    self.indicatorFrame = indicatorFrame
    let geometry = CreationReplyThreadGeometry(
      targetFrame: targetFrame,
      indicatorFrame: indicatorFrame
    )
    _sway = State(initialValue: geometry.initialSway)
  }

  private var geometry: CreationReplyThreadGeometry {
    .init(targetFrame: targetFrame, indicatorFrame: indicatorFrame)
  }

  var body: some View {
    CreationReplyThreadEntrance(
      knot: geometry.knot,
      target: geometry.target,
      // Reduced Motion starts and remains at rest, including the first frame.
      sway: accessibilityReduceMotion ? 0 : sway,
      entranceStartedAt: entranceStartedAt,
      reducesMotion: accessibilityReduceMotion
    )
    .overlay {
      Circle()
        .fill(.tint)
        .frame(width: 6, height: 6)
        .position(geometry.knot)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
    .onAppear {
      settleThread()
    }
    .onChange(of: accessibilityReduceMotion) { _, _ in
      settleThread()
    }
  }

  /// Gives each newly-selected Reply a small, bounded lateral release.
  ///
  /// The two endpoints still follow their live anchors exactly; only the curve
  /// between them settles. This preserves the visual statement that the thread
  /// is tied to the selected card while adding a short physical response.
  private func settleThread() {
    guard accessibilityReduceMotion == false else {
      sway = 0
      return
    }

    withAnimation(.spring(response: 0.72, dampingFraction: 0.72)) {
      sway = 0
    }
  }
}

/// Renders the one-time Reply-thread entrance without turning Home into a
/// continuously clock-driven view.
///
/// The finite Timeline schedule redraws only this presentation leaf while the
/// thread grows from the indicator knot. Once its final date has passed,
/// SwiftUI keeps the settled path without requesting more timeline updates.
private struct CreationReplyThreadEntrance: View {

  let knot: CGPoint
  let target: CGPoint
  let sway: CGFloat
  let entranceStartedAt: Date
  let reducesMotion: Bool

  var body: some View {
    if reducesMotion {
      thread(progress: 1)
    } else {
      TimelineView(
        .explicit(
          CreationReplyThreadEntranceMotion.dates(startingAt: entranceStartedAt)
        )
      ) { context in
        thread(
          progress: CreationReplyThreadEntranceMotion.progress(
            after: context.date.timeIntervalSince(entranceStartedAt)
          )
        )
      }
    }
  }

  private func thread(progress: CGFloat) -> some View {
    CreationReplyThreadShape(knot: knot, target: target, sway: sway)
      .trim(from: 0, to: progress)
      .stroke(
        .tint.opacity(0.82),
        style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
      )
  }
}

/// Defines the bounded, critically damped draw response for a Reply thread.
///
/// This type intentionally contains only pure time-to-progress math plus a
/// finite set of dates. It lets the view use `TimelineView` for the entrance
/// without storing animation phase in the composer, list, or Reply target.
struct CreationReplyThreadEntranceMotion {

  /// The duration over which the thread is visibly tied from knot to Card.
  nonisolated static let duration: TimeInterval = 0.58

  private nonisolated static let frameInterval: TimeInterval = 1.0 / 60.0
  private nonisolated static let damping: Double = 7.6

  /// Supplies a finite 60 fps schedule, so no clock-driven redraw continues
  /// after the entrance has reached its resting state.
  nonisolated static func dates(startingAt date: Date) -> [Date] {
    let frameCount = Int((duration / frameInterval).rounded(.up))
    return (0...frameCount).map { frame in
      date.addingTimeInterval(min(Double(frame) * frameInterval, duration))
    }
  }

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
private struct CreationReplyThreadGeometry {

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

  /// Initial horizontal deflection used before the spring settles the thread.
  var initialSway: CGFloat {
    let horizontalDirection: CGFloat = target.x >= knot.x ? 1 : -1
    let verticalDistance = abs(target.y - knot.y)
    return horizontalDirection * min(max(verticalDistance * 0.06, 10), 22)
  }
}

/// A single, anchor-bound thread with a controllable lateral sway.
///
/// The vertical control points follow the actual target direction, allowing a
/// Reply above or below the input to remain joined without inventing another
/// card relationship.
private struct CreationReplyThreadShape: Shape {

  let knot: CGPoint
  let target: CGPoint
  var sway: CGFloat

  var animatableData: CGFloat {
    get { sway }
    set { sway = newValue }
  }

  func path(in rect: CGRect) -> Path {
    let verticalDistance = target.y - knot.y
    let horizontalDirection: CGFloat = target.x >= knot.x ? 1 : -1
    let restingBend = horizontalDirection * min(max(abs(verticalDistance) * 0.16, 20), 70)
    var path = Path()
    path.move(to: knot)
    path.addCurve(
      to: target,
      control1: CGPoint(
        x: knot.x + restingBend + sway,
        y: knot.y + verticalDistance * 0.22
      ),
      control2: CGPoint(
        x: target.x - restingBend * 0.42 + sway * 0.4,
        y: target.y - verticalDistance * 0.34
      )
    )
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
