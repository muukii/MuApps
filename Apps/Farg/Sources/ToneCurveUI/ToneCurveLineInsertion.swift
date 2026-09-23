//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import CoreGraphics
import SwiftUI
import UIKit

/// Projects a chart location onto the active authored curve.
///
/// The horizontal finger position chooses the input. Output comes from the
/// curve evaluator instead of the finger's imprecise vertical contact area, so
/// inserting a point starts exactly on the visible line.
struct ToneCurveLineInsertion: Equatable, Sendable {

  /// Normalized input selected by the horizontal press location.
  let input: Double

  /// Evaluated output on the active curve at ``input``.
  let output: Double

  init(
    location: CGPoint,
    curve: ToneCurve,
    plotRect: CGRect
  ) {
    let width = max(plotRect.width, 1)
    let requestedInput = Double((location.x - plotRect.minX) / width)
    input = min(max(requestedInput, 0), 1)
    output = ToneCurveEvaluator(curve: curve).output(at: input)
  }
}

/// Reports the local position where a stationary line press is recognized.
///
/// SwiftUI's `LongPressGesture` reports completion without a location. This
/// bridge is intentionally limited to location-bearing recognition; chart-wide
/// point movement remains a native SwiftUI `DragGesture`.
struct ToneCurveLineLongPressGesture: UIGestureRecognizerRepresentable {

  let onRecognized: @MainActor @Sendable (CGPoint) -> Void

  func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
    let recognizer = UILongPressGestureRecognizer()
    recognizer.minimumPressDuration = 0.5
    recognizer.allowableMovement = 6
    return recognizer
  }

  func handleUIGestureRecognizerAction(
    _ recognizer: UILongPressGestureRecognizer,
    context: Context
  ) {
    guard recognizer.state == .began else { return }
    onRecognized(context.converter.localLocation)
  }
}
