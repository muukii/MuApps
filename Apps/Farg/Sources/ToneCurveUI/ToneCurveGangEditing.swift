//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import CoreGraphics
import Foundation

/// Applies one editor operation to either the active curve or linked YRGB curves.
///
/// Gang is deliberately an editing concern. It never becomes part of the
/// rendered `ToneCurveFeature.Curves` and therefore cannot change renderer or
/// cache semantics merely because the link control is toggled.
struct ToneCurveGangEditing {

  /// One point coordinate captured before a linked movement begins.
  struct PointBaseline: Equatable, Sendable {
    let input: Double
    let output: Double
  }

  /// Whether every curve affected by an insertion can accept another point.
  static func canInsertPoint(
    in value: IdentifiedToneCurves,
    activeChannel: ToneCurveFeature.Channel,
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
    in value: inout IdentifiedToneCurves,
    activeChannel: ToneCurveFeature.Channel,
    input: Double,
    isGanged: Bool
  ) -> ToneCurvePointID? {
    let pointID = ToneCurvePointID.interior(UUID())
    var candidate = value

    for channel in targetChannels(
      activeChannel: activeChannel,
      isGanged: isGanged
    ) {
      let output = ToneCurveEvaluator(curve: candidate[channel]).output(at: input)
      guard
        candidate.insertPoint(
          id: pointID,
          input: input,
          output: output,
          in: channel
        )
      else {
        return nil
      }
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
    in value: inout IdentifiedToneCurves,
    activeChannel: ToneCurveFeature.Channel,
    pointID: ToneCurvePointID,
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
    from value: inout IdentifiedToneCurves,
    activeChannel: ToneCurveFeature.Channel,
    pointID: ToneCurvePointID,
    isGanged: Bool
  ) -> Bool {
    var candidate = value
    var didRemovePoint = false

    for channel in targetChannels(
      activeChannel: activeChannel,
      isGanged: isGanged
    ) {
      didRemovePoint = candidate.removePoint(id: pointID, in: channel) || didRemovePoint
    }

    guard didRemovePoint else { return false }
    value = candidate
    return true
  }

  /// Restores every linked curve, or only the selected unlinked curve.
  static func reset(
    _ value: inout IdentifiedToneCurves,
    activeChannel: ToneCurveFeature.Channel,
    isGanged: Bool
  ) {
    if isGanged {
      value.resetAll()
    } else {
      value.reset(channel: activeChannel)
    }
  }

  fileprivate static func pointBaselines(
    in value: IdentifiedToneCurves,
    activeChannel: ToneCurveFeature.Channel,
    pointID: ToneCurvePointID,
    isGanged: Bool
  ) -> [ToneCurveFeature.Channel: PointBaseline]? {
    guard let activePoint = value.point(id: pointID, in: activeChannel) else {
      return nil
    }

    var baselines: [ToneCurveFeature.Channel: PointBaseline] = [:]
    for channel in targetChannels(
      activeChannel: activeChannel,
      isGanged: isGanged
    ) {
      if let point = value.point(id: pointID, in: channel) {
        baselines[channel] = PointBaseline(
          input: point.input,
          output: point.output
        )
        continue
      }

      // Endpoints have canonical identities and must already exist in every
      // valid curve. Only independently inserted interior points can be absent.
      guard case .interior = pointID else { return nil }
      var insertionProbe = value[channel]
      let output = ToneCurveEvaluator(curve: insertionProbe).output(
        at: activePoint.input
      )
      guard
        insertionProbe.insertPoint(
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
    in value: inout IdentifiedToneCurves,
    pointID: ToneCurvePointID,
    baselines: [ToneCurveFeature.Channel: PointBaseline],
    inputDelta: Double,
    outputDelta: Double
  ) -> Bool {
    guard inputDelta != 0 || outputDelta != 0 else { return true }
    var candidate = value

    for channel in ToneCurveFeature.Channel.allCases {
      guard let baseline = baselines[channel] else { continue }
      let input = baseline.input + inputDelta
      let output = baseline.output + outputDelta

      if candidate.index(of: pointID, in: channel) != nil {
        candidate.movePoint(
          id: pointID,
          input: input,
          output: output,
          in: channel
        )
      } else {
        guard
          candidate.insertPoint(
            id: pointID,
            input: input,
            output: output,
            in: channel
          )
        else {
          return false
        }
      }
    }

    value = candidate
    return true
  }

  private static func targetChannels(
    activeChannel: ToneCurveFeature.Channel,
    isGanged: Bool
  ) -> [ToneCurveFeature.Channel] {
    isGanged ? ToneCurveFeature.Channel.allCases : [activeChannel]
  }
}

/// Captures all per-channel baselines when one chart drag is recognized.
///
/// Missing counterparts remain virtual until post-recognition movement is
/// nonzero. Crossing SwiftUI's drag threshold therefore cannot insert a point
/// or alter any curve by itself.
struct ToneCurveGangDrag: Equatable, Sendable {

  private let pointID: ToneCurvePointID
  private let relativeDrag: ToneCurveRelativeDrag
  private let baselines: [ToneCurveFeature.Channel: ToneCurveGangEditing.PointBaseline]

  init?(
    value: IdentifiedToneCurves,
    activeChannel: ToneCurveFeature.Channel,
    pointID: ToneCurvePointID,
    isGanged: Bool,
    recognitionTranslation: CGSize
  ) {
    guard let activePoint = value.point(id: pointID, in: activeChannel),
      let baselines = ToneCurveGangEditing.pointBaselines(
        in: value,
        activeChannel: activeChannel,
        pointID: pointID,
        isGanged: isGanged
      )
    else {
      return nil
    }

    self.pointID = pointID
    relativeDrag = ToneCurveRelativeDrag(
      point: activePoint,
      recognitionTranslation: recognitionTranslation
    )
    self.baselines = baselines
  }

  /// Applies the total post-recognition translation from captured baselines.
  @discardableResult
  func movePoint(
    in value: inout IdentifiedToneCurves,
    translation: CGSize,
    plotSize: CGSize
  ) -> Bool {
    let coordinate = relativeDrag.coordinate(
      for: translation,
      plotSize: plotSize
    )
    return ToneCurveGangEditing.applyMovement(
      in: &value,
      pointID: pointID,
      baselines: baselines,
      inputDelta: coordinate.input - relativeDrag.originInput,
      outputDelta: coordinate.output - relativeDrag.originOutput
    )
  }
}
