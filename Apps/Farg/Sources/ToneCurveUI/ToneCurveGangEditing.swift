//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import CoreGraphics
import Foundation

/// Applies one editor operation to either the active curve or linked YRGB curves.
///
/// Gang is deliberately an editing concern. It never becomes part of
/// ``ToneCurveEditorValue`` and therefore cannot change renderer or cache
/// semantics merely because the link control is toggled.
struct ToneCurveGangEditing {

  /// One point coordinate captured before a linked movement begins.
  struct PointBaseline: Equatable, Sendable {
    let input: Double
    let output: Double
  }

  /// Whether every curve affected by an insertion can accept another point.
  static func canInsertPoint(
    in value: ToneCurveEditorValue,
    activeChannel: ToneCurveChannel,
    isGanged: Bool
  ) -> Bool {
    targetChannels(
      activeChannel: activeChannel,
      isGanged: isGanged
    ).allSatisfy { value[$0].canInsertPoint }
  }

  /// Inserts one logical point without partially changing a linked value.
  ///
  /// Every affected curve receives the same stable identity. Its output is
  /// evaluated independently so inserting on a pre-existing curve begins at
  /// that curve's current visible line.
  @discardableResult
  static func insertPoint(
    in value: inout ToneCurveEditorValue,
    activeChannel: ToneCurveChannel,
    input: Double,
    isGanged: Bool
  ) -> ToneCurve.Point.ID? {
    let pointID = ToneCurve.Point.ID.interior(UUID())
    var candidate = value

    for channel in targetChannels(
      activeChannel: activeChannel,
      isGanged: isGanged
    ) {
      var curve = candidate[channel]
      let output = ToneCurveEvaluator(curve: curve).output(at: input)
      guard
        curve.insertPoint(
          id: pointID,
          input: input,
          output: output
        ) != nil
      else {
        return nil
      }
      candidate[channel] = curve
    }

    value = candidate
    return pointID
  }

  /// Applies one normalized offset from each affected curve's own baseline.
  ///
  /// A point authored while unlinked has no counterpart identities. Its first
  /// linked movement creates counterparts at the other curves' evaluated
  /// positions and applies the requested delta in the same transaction.
  @discardableResult
  static func offsetPoint(
    in value: inout ToneCurveEditorValue,
    activeChannel: ToneCurveChannel,
    pointID: ToneCurve.Point.ID,
    inputDelta: Double,
    outputDelta: Double,
    isGanged: Bool
  ) -> Bool {
    guard
      let baselines = pointBaselines(
        in: value,
        activeChannel: activeChannel,
        pointID: pointID,
        isGanged: isGanged
      )
    else {
      return false
    }

    return applyMovement(
      in: &value,
      pointID: pointID,
      baselines: baselines,
      inputDelta: inputDelta,
      outputDelta: outputDelta
    )
  }

  /// Removes matching linked identities without touching unrelated points.
  @discardableResult
  static func removePoint(
    from value: inout ToneCurveEditorValue,
    activeChannel: ToneCurveChannel,
    pointID: ToneCurve.Point.ID,
    isGanged: Bool
  ) -> Bool {
    var candidate = value
    var didRemovePoint = false

    for channel in targetChannels(
      activeChannel: activeChannel,
      isGanged: isGanged
    ) {
      var curve = candidate[channel]
      didRemovePoint = curve.removePoint(id: pointID) || didRemovePoint
      candidate[channel] = curve
    }

    guard didRemovePoint else { return false }
    value = candidate
    return true
  }

  /// Restores every linked curve, or only the selected unlinked curve.
  static func reset(
    _ value: inout ToneCurveEditorValue,
    activeChannel: ToneCurveChannel,
    isGanged: Bool
  ) {
    if isGanged {
      value.resetAll()
    } else {
      value.reset(channel: activeChannel)
    }
  }

  fileprivate static func pointBaselines(
    in value: ToneCurveEditorValue,
    activeChannel: ToneCurveChannel,
    pointID: ToneCurve.Point.ID,
    isGanged: Bool
  ) -> [ToneCurveChannel: PointBaseline]? {
    guard let activePoint = value[activeChannel].point(id: pointID) else {
      return nil
    }

    var baselines: [ToneCurveChannel: PointBaseline] = [:]
    for channel in targetChannels(
      activeChannel: activeChannel,
      isGanged: isGanged
    ) {
      let curve = value[channel]
      if let point = curve.point(id: pointID) {
        baselines[channel] = PointBaseline(
          input: point.input,
          output: point.output
        )
        continue
      }

      // Endpoints have canonical identities and must already exist in every
      // valid curve. Only independently inserted interior points can be absent.
      guard case .interior = pointID else { return nil }
      let output = ToneCurveEvaluator(curve: curve).output(
        at: activePoint.input
      )
      var insertionProbe = curve
      guard
        insertionProbe.insertPoint(
          id: pointID,
          input: activePoint.input,
          output: output
        ) != nil
      else {
        return nil
      }
      baselines[channel] = PointBaseline(
        input: activePoint.input,
        output: output
      )
    }
    return baselines
  }

  fileprivate static func applyMovement(
    in value: inout ToneCurveEditorValue,
    pointID: ToneCurve.Point.ID,
    baselines: [ToneCurveChannel: PointBaseline],
    inputDelta: Double,
    outputDelta: Double
  ) -> Bool {
    guard inputDelta != 0 || outputDelta != 0 else { return true }
    var candidate = value

    for channel in ToneCurveChannel.allCases {
      guard let baseline = baselines[channel] else { continue }
      let input = baseline.input + inputDelta
      let output = baseline.output + outputDelta
      var curve = candidate[channel]

      if curve.point(id: pointID) != nil {
        curve.movePoint(
          id: pointID,
          input: input,
          output: output
        )
      } else {
        guard
          curve.insertPoint(
            id: pointID,
            input: input,
            output: output
          ) != nil
        else {
          return false
        }
      }
      candidate[channel] = curve
    }

    value = candidate
    return true
  }

  private static func targetChannels(
    activeChannel: ToneCurveChannel,
    isGanged: Bool
  ) -> [ToneCurveChannel] {
    isGanged ? ToneCurveChannel.allCases : [activeChannel]
  }
}

/// Captures all per-channel baselines when one chart drag is recognized.
///
/// Missing counterparts remain virtual until post-recognition movement is
/// nonzero. Crossing SwiftUI's drag threshold therefore cannot insert a point
/// or alter any curve by itself.
struct ToneCurveGangDrag: Equatable, Sendable {

  private let relativeDrag: ToneCurveRelativeDrag
  private let baselines: [ToneCurveChannel: ToneCurveGangEditing.PointBaseline]

  init?(
    value: ToneCurveEditorValue,
    activeChannel: ToneCurveChannel,
    pointID: ToneCurve.Point.ID,
    isGanged: Bool,
    recognitionTranslation: CGSize
  ) {
    guard let activePoint = value[activeChannel].point(id: pointID),
      let baselines = ToneCurveGangEditing.pointBaselines(
        in: value,
        activeChannel: activeChannel,
        pointID: pointID,
        isGanged: isGanged
      )
    else {
      return nil
    }

    relativeDrag = ToneCurveRelativeDrag(
      point: activePoint,
      recognitionTranslation: recognitionTranslation
    )
    self.baselines = baselines
  }

  /// Applies the total post-recognition translation from captured baselines.
  @discardableResult
  func movePoint(
    in value: inout ToneCurveEditorValue,
    translation: CGSize,
    plotSize: CGSize
  ) -> Bool {
    let coordinate = relativeDrag.coordinate(
      for: translation,
      plotSize: plotSize
    )
    return ToneCurveGangEditing.applyMovement(
      in: &value,
      pointID: relativeDrag.pointID,
      baselines: baselines,
      inputDelta: coordinate.input - relativeDrag.originInput,
      outputDelta: coordinate.output - relativeDrag.originOutput
    )
  }
}
