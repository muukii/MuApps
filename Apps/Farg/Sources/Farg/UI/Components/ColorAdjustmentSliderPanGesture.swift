//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import SwiftUI
import UIKit

/// Bridges a direction-aware UIKit pan into `ColorAdjustmentSlider`.
///
/// The recognizer fails before beginning when motion is dominated by the
/// control's cross axis. Orthogonal scroll views may recognize alongside the
/// slider, while a same-axis scroll view waits for the slider's direction
/// decision.
struct ColorAdjustmentSliderPanGesture: UIGestureRecognizerRepresentable {

  /// A local-space pan update delivered to the slider.
  enum Event: Equatable, Sendable {
    /// Primary-axis tracking has begun after UIKit resolves gesture intent.
    case began

    /// The post-recognition primary-axis translation and velocity changed.
    case changed(translation: CGFloat, velocity: CGFloat)

    /// Tracking ended with its final translation and velocity in points per second.
    case ended(translation: CGFloat, velocity: CGFloat)

    /// UIKit cancelled tracking, or the recognizer otherwise failed after beginning.
    case cancelled
  }

  let orientation: ColorAdjustmentSlider.Orientation
  let isEnabled: Bool
  let onEvent: @MainActor @Sendable (Event) -> Void

  func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
    Coordinator(orientation: orientation)
  }

  func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
    let recognizer = UIPanGestureRecognizer()
    recognizer.minimumNumberOfTouches = 1
    recognizer.maximumNumberOfTouches = 1
    recognizer.cancelsTouchesInView = false
    recognizer.delegate = context.coordinator
    recognizer.isEnabled = isEnabled
    return recognizer
  }

  func updateUIGestureRecognizer(
    _ recognizer: UIPanGestureRecognizer,
    context: Context
  ) {
    context.coordinator.orientation = orientation
    recognizer.isEnabled = isEnabled
  }

  func handleUIGestureRecognizerAction(
    _ recognizer: UIPanGestureRecognizer,
    context: Context
  ) {
    let translation =
      context.converter.localTranslation
      ?? recognizer.translation(in: recognizer.view)
    let velocity =
      context.converter.localVelocity
      ?? recognizer.velocity(in: recognizer.view)

    switch recognizer.state {
    case .began:
      // UIPanGestureRecognizer has already crossed its recognition threshold.
      // Treat that translation as the origin so recognition never moves value.
      context.coordinator.recognitionTranslation = orientation.primaryValue(in: translation)
      context.coordinator.hasBegun = true
      onEvent(.began)

    case .changed:
      guard context.coordinator.hasBegun else { return }
      onEvent(
        .changed(
          translation: orientation.primaryValue(in: translation)
            - context.coordinator.recognitionTranslation,
          velocity: orientation.primaryValue(in: velocity)
        )
      )

    case .ended:
      guard context.coordinator.hasBegun else { return }
      let event = Event.ended(
        translation: orientation.primaryValue(in: translation)
          - context.coordinator.recognitionTranslation,
        velocity: orientation.primaryValue(in: velocity)
      )
      context.coordinator.resetTracking()
      onEvent(event)

    case .cancelled, .failed:
      guard context.coordinator.hasBegun else { return }
      context.coordinator.resetTracking()
      onEvent(.cancelled)

    case .possible:
      break

    @unknown default:
      guard context.coordinator.hasBegun else { return }
      context.coordinator.resetTracking()
      onEvent(.cancelled)
    }
  }

  /// Owns UIKit delegate arbitration and per-recognition translation state.
  final class Coordinator: NSObject, UIGestureRecognizerDelegate {

    fileprivate var orientation: ColorAdjustmentSlider.Orientation
    fileprivate var recognitionTranslation: CGFloat = 0
    fileprivate var hasBegun = false

    fileprivate init(orientation: ColorAdjustmentSlider.Orientation) {
      self.orientation = orientation
    }

    /// Rejects cross-axis intent before the slider begins tracking.
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
      guard let recognizer = gestureRecognizer as? UIPanGestureRecognizer else {
        return true
      }

      let velocity = recognizer.velocity(in: recognizer.view)
      let intent =
        velocity == .zero
        ? recognizer.translation(in: recognizer.view)
        : velocity
      return orientation.hasPrimaryIntent(intent)
    }

    /// Lets an orthogonal scroll view observe the same touch stream.
    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      guard let scrollView = otherGestureRecognizer.owningScrollView else {
        return false
      }
      return orientation.isOrthogonal(toScrollableAxisOf: scrollView)
    }

    /// Gives a same-axis slider time to accept or reject before scrolling begins.
    ///
    /// If the slider rejects the direction in `gestureRecognizerShouldBegin`,
    /// the scroll view is released immediately. A recognized vertical slider
    /// therefore owns vertical adjustment instead of moving both value and page.
    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      guard let scrollView = otherGestureRecognizer.owningScrollView else {
        return false
      }
      return orientation.isScrollableAxis(of: scrollView)
    }

    fileprivate func resetTracking() {
      recognitionTranslation = 0
      hasBegun = false
    }
  }
}

extension ColorAdjustmentSlider.Orientation {

  fileprivate func primaryValue(in point: CGPoint) -> CGFloat {
    switch self {
    case .horizontal:
      point.x
    case .vertical:
      point.y
    }
  }

  fileprivate func hasPrimaryIntent(_ point: CGPoint) -> Bool {
    switch self {
    case .horizontal:
      abs(point.x) > abs(point.y)
    case .vertical:
      abs(point.y) > abs(point.x)
    }
  }

  fileprivate func isScrollableAxis(of scrollView: UIScrollView) -> Bool {
    switch self {
    case .horizontal:
      scrollView.canScrollHorizontally
    case .vertical:
      scrollView.canScrollVertically
    }
  }

  fileprivate func isOrthogonal(toScrollableAxisOf scrollView: UIScrollView) -> Bool {
    switch self {
    case .horizontal:
      scrollView.canScrollVertically && scrollView.canScrollHorizontally == false
    case .vertical:
      scrollView.canScrollHorizontally && scrollView.canScrollVertically == false
    }
  }
}

extension UIGestureRecognizer {

  fileprivate var owningScrollView: UIScrollView? {
    guard let scrollView = view as? UIScrollView else { return nil }
    guard self === scrollView.panGestureRecognizer else { return nil }
    return scrollView
  }
}

extension UIScrollView {

  fileprivate var canScrollHorizontally: Bool {
    alwaysBounceHorizontal
      || contentSize.width + adjustedContentInset.left + adjustedContentInset.right
        > bounds.width
  }

  fileprivate var canScrollVertically: Bool {
    alwaysBounceVertical
      || contentSize.height + adjustedContentInset.top + adjustedContentInset.bottom
        > bounds.height
  }
}
