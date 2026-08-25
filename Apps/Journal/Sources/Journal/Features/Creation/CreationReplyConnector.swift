import JournalVault
import SwiftUI
import TypedIdentifier

/// Stable anchors emitted by the Reply source card and the detached composer.
///
/// The connector deliberately reads these values through a shared coordinate
/// space instead of publishing geometry into composer state. A Reply's storage
/// destination remains independent from whether its card is currently realized
/// by the lazy list.
enum CreationReplyConnectorAnchor: Hashable {
  case composer
  case target(JournalVault.CardEdge.TypedID)
}

/// Collects the layout anchors needed to draw the Reply relationship.
struct CreationReplyConnectorAnchorPreferenceKey: PreferenceKey {
  static let defaultValue: [CreationReplyConnectorAnchor: Anchor<CGRect>] = [:]

  static func reduce(
    value: inout [CreationReplyConnectorAnchor: Anchor<CGRect>],
    nextValue: () -> [CreationReplyConnectorAnchor: Anchor<CGRect>]
  ) {
    value.merge(nextValue(), uniquingKeysWith: { _, next in next })
  }
}

/// Names the common layout coordinate space shared by Home and its composer.
enum CreationReplyConnectorCoordinateSpace {
  static let name = "CreationReplyConnectorCoordinateSpace"
}

/// Draws the non-interactive visual relationship from the composer to a Reply.
///
/// A connector exists only while both endpoints are materialized. In
/// particular, this avoids inventing a destination position for a selected row
/// that has been virtualized out of Home's lazy list.
struct CreationReplyConnector: View {

  let targetFrame: CGRect
  let composerFrame: CGRect

  var body: some View {
    Self.path(targetFrame: targetFrame, composerFrame: composerFrame)
      .stroke(
        .tint.opacity(0.82),
        style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
      )
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }

  /// Returns an upward ray that always starts at the composer.
  ///
  /// When the selected card is above the composer, the ray reaches its lower
  /// edge. If the card has moved below the composer, the presentation remains
  /// an upward ray instead of suggesting a loop or a downward route. The
  /// selected-card outline remains the explicit cue for that detached target.
  private static func path(targetFrame: CGRect, composerFrame: CGRect) -> Path {
    let target = CGPoint(
      x: targetFrame.minX + min(targetFrame.width * 0.18, 44),
      y: targetFrame.maxY - 2
    )
    let composer = CGPoint(
      x: composerFrame.minX + 52,
      y: composerFrame.minY + 2
    )
    let verticalDistance = composer.y - target.y
    var path = Path()
    path.move(to: composer)

    guard verticalDistance > 0 else {
      let horizontalOffset = target.x - composer.x
      let rayDirection: CGFloat = horizontalOffset >= 0 ? 1 : -1
      let rayHeight = min(max(abs(verticalDistance) * 0.25, 52), 120)
      let rayWidth = min(max(abs(horizontalOffset) * 0.35, 12), 32)
      let rayEnd = CGPoint(
        x: composer.x + rayDirection * rayWidth,
        y: composer.y - rayHeight
      )
      path.addCurve(
        to: rayEnd,
        control1: CGPoint(x: composer.x, y: composer.y - rayHeight * 0.35),
        control2: CGPoint(x: rayEnd.x, y: composer.y - rayHeight * 0.72)
      )
      return path
    }

    let bend = min(max(verticalDistance * 0.35, 36), 180)
    path.addCurve(
      to: target,
      control1: CGPoint(x: composer.x, y: composer.y - bend),
      control2: CGPoint(x: target.x, y: target.y + bend)
    )
    return path
  }
}

/// The matched-geometry marker around the selected Reply placement.
///
/// The source card uses the edge identity rather than its card identity because
/// one authored card can appear in multiple tree placements.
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
