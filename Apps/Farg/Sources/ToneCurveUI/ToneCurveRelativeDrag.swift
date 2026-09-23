//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import CoreGraphics

/// Captures the selected point when SwiftUI recognizes a drag.
///
/// `DragGesture` reports translation from touch-down even though its first
/// change callback arrives only after `minimumDistance`. Keeping that first
/// reported translation as a baseline prevents the recognition distance from
/// becoming authored point movement.
struct ToneCurveRelativeDrag: Equatable, Sendable {

  /// Slows chart movement so a finger can author smaller coordinate changes.
  static let movementScale = 0.8

  /// One unclamped normalized destination produced from a drag translation.
  struct Coordinate: Equatable, Sendable {
    /// Horizontal destination before the curve applies neighbor constraints.
    let input: Double

    /// Vertical destination before the curve applies range constraints.
    let output: Double
  }

  let pointID: ToneCurve.Point.ID
  let originInput: Double
  let originOutput: Double
  let recognitionTranslation: CGSize

  init(
    point: ToneCurve.Point,
    recognitionTranslation: CGSize
  ) {
    pointID = point.id
    originInput = point.input
    originOutput = point.output
    self.recognitionTranslation = recognitionTranslation
  }

  /// Converts post-recognition translation into normalized curve movement.
  func coordinate(
    for translation: CGSize,
    plotSize: CGSize
  ) -> Coordinate {
    let width = max(plotSize.width, 1)
    let height = max(plotSize.height, 1)
    let trackedWidth =
      (translation.width - recognitionTranslation.width) * Self.movementScale
    let trackedHeight =
      (translation.height - recognitionTranslation.height) * Self.movementScale
    return Coordinate(
      input: originInput + Double(trackedWidth / width),
      output: originOutput - Double(trackedHeight / height)
    )
  }
}
