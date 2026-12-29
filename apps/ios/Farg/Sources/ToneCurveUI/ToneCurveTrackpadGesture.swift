//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import SwiftUI
import UIKit

/// One phase of the Tone Curve chart's direct-touch lifecycle.
///
/// The reusable ToneCurveUI module reports interaction facts only. Its host
/// decides whether those facts produce haptics or another form of feedback.
public enum ToneCurveTrackpadEvent: Equatable, Sendable {
  /// A single supported touch landed inside the chart.
  case touchDown

  /// Movement crossed the same threshold used by the authoring drag.
  case began

  /// The active touch moved at the supplied local speed in points per second.
  case moved(speed: CGFloat)

  /// The active touch lifted normally, whether or not movement began.
  case ended

  /// UIKit interrupted the active touch sequence.
  case cancelled
}

/// Observes raw chart touches without participating in gesture arbitration.
///
/// Curve authoring remains owned by the existing SwiftUI `DragGesture`. This
/// observer never prevents, and cannot be prevented by, the point buttons,
/// curve-line long press, authoring drag, or enclosing scroll view.
struct ToneCurveTrackpadGesture: UIGestureRecognizerRepresentable {

  let onEvent: @MainActor @Sendable (ToneCurveTrackpadEvent) -> Void

  func makeUIGestureRecognizer(context: Context) -> ToneCurveTrackpadTouchRecognizer {
    let recognizer = ToneCurveTrackpadTouchRecognizer()
    recognizer.onEvent = onEvent
    return recognizer
  }

  func updateUIGestureRecognizer(
    _ recognizer: ToneCurveTrackpadTouchRecognizer,
    context: Context
  ) {
    recognizer.onEvent = onEvent
  }

  func handleUIGestureRecognizerAction(
    _: ToneCurveTrackpadTouchRecognizer,
    context _: Context
  ) {}
}

/// Converts locations and timestamps into a deterministic tactile lifecycle.
///
/// This state is separate from UIKit so threshold and speed behavior can be
/// regression-tested without synthesizing touch delivery.
struct ToneCurveTrackpadTouchTracker: Equatable, Sendable {

  /// Matches the authoring gesture's minimum movement distance.
  static let movementThreshold: CGFloat = 6

  private var initialLocation: CGPoint?
  private var previousLocation: CGPoint?
  private var previousTimestamp: TimeInterval?
  private var hasBegun = false

  /// Starts observing one touch and emits its immediate boundary event.
  mutating func touchDown(
    at location: CGPoint,
    timestamp: TimeInterval
  ) -> [ToneCurveTrackpadEvent] {
    initialLocation = location
    previousLocation = location
    previousTimestamp = timestamp
    hasBegun = false
    return [.touchDown]
  }

  /// Emits threshold and speed events for one new touch sample.
  mutating func move(
    to location: CGPoint,
    timestamp: TimeInterval
  ) -> [ToneCurveTrackpadEvent] {
    guard
      let initialLocation,
      let previousLocation,
      let previousTimestamp
    else {
      return []
    }

    var events: [ToneCurveTrackpadEvent] = []
    if hasBegun == false,
      Self.distance(from: initialLocation, to: location) >= Self.movementThreshold
    {
      hasBegun = true
      events.append(.began)
    }

    if hasBegun {
      let elapsed = max(timestamp - previousTimestamp, 1.0 / 240.0)
      let speed = Self.distance(from: previousLocation, to: location) / CGFloat(elapsed)
      events.append(.moved(speed: speed))
    }

    self.previousLocation = location
    self.previousTimestamp = timestamp
    return events
  }

  /// Finishes an active touch with a normal boundary event.
  mutating func end() -> [ToneCurveTrackpadEvent] {
    guard initialLocation != nil else { return [] }
    reset()
    return [.ended]
  }

  /// Finishes an active touch without promising a normal release.
  mutating func cancel() -> [ToneCurveTrackpadEvent] {
    guard initialLocation != nil else { return [] }
    reset()
    return [.cancelled]
  }

  private mutating func reset() {
    initialLocation = nil
    previousLocation = nil
    previousTimestamp = nil
    hasBegun = false
  }

  private static func distance(from start: CGPoint, to end: CGPoint) -> CGFloat {
    hypot(end.x - start.x, end.y - start.y)
  }
}

/// A passive one-touch recognizer used only to expose raw UIKit touch timing.
@MainActor
final class ToneCurveTrackpadTouchRecognizer: UIGestureRecognizer {

  var onEvent: (@MainActor @Sendable (ToneCurveTrackpadEvent) -> Void)?

  private weak var activeTouch: UITouch?
  private var tracker = ToneCurveTrackpadTouchTracker()

  override init(target: Any?, action: Selector?) {
    super.init(target: target, action: action)
    cancelsTouchesInView = false
    delaysTouchesBegan = false
    delaysTouchesEnded = false
    requiresExclusiveTouchType = false
    allowedTouchTypes = [
      NSNumber(value: UITouch.TouchType.direct.rawValue),
      NSNumber(value: UITouch.TouchType.pencil.rawValue),
    ]
  }

  override func reset() {
    super.reset()
    activeTouch = nil
    tracker = ToneCurveTrackpadTouchTracker()
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
    guard activeTouch == nil,
      event.allTouches?.count == 1,
      touches.count == 1,
      let touch = touches.first
    else {
      cancelActiveTouch()
      return
    }

    activeTouch = touch
    emit(
      tracker.touchDown(
        at: touch.location(in: view),
        timestamp: touch.timestamp
      )
    )
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
    guard
      event.allTouches?.count == 1,
      let activeTouch,
      touches.contains(where: { $0 === activeTouch })
    else {
      cancelActiveTouch()
      return
    }

    var didBegin = false
    var latestSpeed: CGFloat?
    for touch in event.coalescedTouches(for: activeTouch) ?? [activeTouch] {
      for trackerEvent in tracker.move(
        to: touch.location(in: view),
        timestamp: touch.timestamp
      ) {
        switch trackerEvent {
        case .began:
          didBegin = true
        case .moved(let speed):
          latestSpeed = speed
        case .touchDown, .ended, .cancelled:
          assertionFailure("Move tracking emitted a boundary event")
        }
      }
    }

    // UIKit delivers historical coalesced points together. Feed the haptic
    // driver the newest instantaneous speed rather than a stale first sample.
    if didBegin {
      onEvent?(.began)
    }
    if let latestSpeed {
      onEvent?(.moved(speed: latestSpeed))
    }
  }

  override func touchesEnded(_ touches: Set<UITouch>, with _: UIEvent) {
    guard let activeTouch, touches.contains(where: { $0 === activeTouch }) else {
      return
    }

    emit(tracker.end())
    self.activeTouch = nil
    state = .failed
  }

  override func touchesCancelled(_: Set<UITouch>, with _: UIEvent) {
    cancelActiveTouch()
  }

  override func canPrevent(_: UIGestureRecognizer) -> Bool {
    false
  }

  override func canBePrevented(by _: UIGestureRecognizer) -> Bool {
    false
  }

  private func cancelActiveTouch() {
    emit(tracker.cancel())
    activeTouch = nil
    state = .failed
  }

  private func emit(_ events: [ToneCurveTrackpadEvent]) {
    for event in events {
      onEvent?(event)
    }
  }
}
