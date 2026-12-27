import BrightroomParametric
import CoreGraphics
import SwiftUI
import Testing

@testable import ToneCurveUI

@Suite("Tone Curve UI interactions")
struct ToneCurveInteractionTests {

  @Test
  func trackpadFeedbackStartsAtTouchDownThenWaitsForMovementThreshold() throws {
    var tracker = ToneCurveTrackpadTouchTracker()

    #expect(
      tracker.touchDown(at: .zero, timestamp: 10)
        == [.touchDown]
    )
    #expect(
      tracker.move(to: CGPoint(x: 3, y: 4), timestamp: 10.05)
        == []
    )

    let thresholdEvents = tracker.move(
      to: CGPoint(x: 6, y: 0),
      timestamp: 10.1
    )
    #expect(thresholdEvents.first == .began)
    guard case .moved(let speed) = try #require(thresholdEvents.last) else {
      Issue.record("Expected movement speed after the threshold event")
      return
    }
    #expect(abs(speed - 100) < 0.000_001)
    #expect(tracker.end() == [.ended])
  }

  @Test
  func stationaryTrackpadTouchEndsWithoutBeginningMovement() {
    var tracker = ToneCurveTrackpadTouchTracker()

    #expect(
      tracker.touchDown(at: CGPoint(x: 20, y: 40), timestamp: 2)
        == [.touchDown]
    )
    #expect(tracker.end() == [.ended])
    #expect(tracker.end() == [])
  }

  @Test
  func cancelledTrackpadTouchHasNoNormalEnd() {
    var tracker = ToneCurveTrackpadTouchTracker()

    _ = tracker.touchDown(at: .zero, timestamp: 0)
    #expect(tracker.cancel() == [.cancelled])
    #expect(tracker.end() == [])
  }

  @Test
  func relativeDragUsesEightyPercentPostRecognitionMovement() throws {
    var curve = ToneCurve()
    let insertedIndex = curve.insertPoint(input: 0.4, output: 0.6)
    let index = try #require(insertedIndex)
    let point = curve.points[index]
    let recognitionTranslation = CGSize(width: 6, height: 2)
    let drag = ToneCurveRelativeDrag(
      point: point,
      recognitionTranslation: recognitionTranslation
    )

    let recognitionCoordinate = drag.coordinate(
      for: recognitionTranslation,
      plotSize: CGSize(width: 200, height: 100)
    )
    let translatedCoordinate = drag.coordinate(
      for: CGSize(width: 26, height: -8),
      plotSize: CGSize(width: 200, height: 100)
    )

    #expect(recognitionCoordinate.input == 0.4)
    #expect(recognitionCoordinate.output == 0.6)
    #expect(ToneCurveRelativeDrag.movementScale == 0.8)
    #expect(abs(translatedCoordinate.input - 0.48) < 0.000_001)
    #expect(abs(translatedCoordinate.output - 0.68) < 0.000_001)
  }

  @Test
  func relativeDragMovesAnEndpointOnBothAxes() throws {
    var curve = ToneCurve()
    let point = curve.points[0]
    let recognitionTranslation = CGSize(width: 6, height: 2)
    let drag = ToneCurveRelativeDrag(
      point: point,
      recognitionTranslation: recognitionTranslation
    )

    let coordinate = drag.coordinate(
      for: CGSize(width: 26, height: -8),
      plotSize: CGSize(width: 200, height: 100)
    )
    curve.movePoint(
      at: 0,
      input: coordinate.input,
      output: coordinate.output
    )

    #expect(abs(curve.points[0].input - 0.08) < 0.000_001)
    #expect(abs(curve.points[0].output - 0.08) < 0.000_001)
  }

  @Test
  func lineInsertionProjectsThePressOntoTheActiveCurve() throws {
    var curve = ToneCurve()
    let controlPointIndex = curve.insertPoint(input: 0.5, output: 0.8)
    _ = try #require(controlPointIndex)
    let plotRect = CGRect(x: 20, y: 30, width: 200, height: 100)

    let insertion = ToneCurveLineInsertion(
      location: CGPoint(x: 70, y: 500),
      curve: curve,
      plotRect: plotRect
    )

    #expect(insertion.input == 0.25)
    #expect(
      insertion.output
        == ToneCurveEvaluator(curve: curve).output(at: insertion.input)
    )
  }

  @Test
  func gangedInsertionSharesOnePointIdentityAcrossYRGB() throws {
    var curves = ToneCurveFeature.Curves()
    curves.red.moveWhiteEndpoint(output: 0.8)
    curves.green.moveWhiteEndpoint(output: 0.6)
    curves.blue.moveWhiteEndpoint(output: 0.4)
    var value = IdentifiedToneCurves(curves: curves)
    let input = 0.4
    let expectedOutputs = Dictionary(
      uniqueKeysWithValues: ToneCurveFeature.Channel.allCases.map { channel in
        (
          channel,
          ToneCurveEvaluator(curve: value[channel]).output(at: input)
        )
      }
    )

    let insertedPointID = ToneCurveGangEditing.insertPoint(
      in: &value,
      activeChannel: .y,
      input: input,
      isGanged: true
    )
    let pointID = try #require(insertedPointID)

    for channel in ToneCurveFeature.Channel.allCases {
      let point = try #require(value.point(id: pointID, in: channel))
      #expect(point.input == input)
      #expect(point.output == expectedOutputs[channel])
    }
  }

  @Test
  func gangedDragHasNoRecognitionJumpAndUsesPerChannelBaselines() throws {
    var value = IdentifiedToneCurves()
    let insertedPointID = ToneCurveGangEditing.insertPoint(
      in: &value,
      activeChannel: .y,
      input: 0.4,
      isGanged: true
    )
    let pointID = try #require(insertedPointID)
    let didOffsetRed = ToneCurveGangEditing.offsetPoint(
      in: &value,
      activeChannel: .red,
      pointID: pointID,
      inputDelta: 0.05,
      outputDelta: 0.1,
      isGanged: false
    )
    #expect(didOffsetRed)
    let baselines = value
    let recognitionTranslation = CGSize(width: 6, height: 2)
    let drag = try #require(
      ToneCurveGangDrag(
        value: value,
        activeChannel: .red,
        pointID: pointID,
        isGanged: true,
        recognitionTranslation: recognitionTranslation
      )
    )

    let didApplyRecognition = drag.movePoint(
      in: &value,
      translation: recognitionTranslation,
      plotSize: CGSize(width: 200, height: 100)
    )
    #expect(didApplyRecognition)
    #expect(value == baselines)

    let didApplyMovement = drag.movePoint(
      in: &value,
      translation: CGSize(width: 26, height: -8),
      plotSize: CGSize(width: 200, height: 100)
    )
    #expect(didApplyMovement)
    for channel in ToneCurveFeature.Channel.allCases {
      let baseline = try #require(baselines.point(id: pointID, in: channel))
      let point = try #require(value.point(id: pointID, in: channel))
      #expect(abs(point.input - (baseline.input + 0.08)) < 0.000_001)
      #expect(abs(point.output - (baseline.output + 0.08)) < 0.000_001)
    }
  }

  @Test
  func reGangingDoesNotRewriteDivergentCurvesBeforeAnEdit() throws {
    var curves = ToneCurveFeature.Curves()
    curves.green.moveWhiteEndpoint(output: 0.7)
    var value = IdentifiedToneCurves(curves: curves)
    let independentPointID = ToneCurveGangEditing.insertPoint(
      in: &value,
      activeChannel: .red,
      input: 0.4,
      isGanged: false
    )
    let pointID = try #require(independentPointID)
    let beforeReGanging = value
    let recognitionTranslation = CGSize(width: 6, height: 2)

    let drag = try #require(
      ToneCurveGangDrag(
        value: value,
        activeChannel: .red,
        pointID: pointID,
        isGanged: true,
        recognitionTranslation: recognitionTranslation
      )
    )
    #expect(value == beforeReGanging)

    let didApplyRecognition = drag.movePoint(
      in: &value,
      translation: recognitionTranslation,
      plotSize: CGSize(width: 200, height: 100)
    )
    #expect(didApplyRecognition)
    #expect(value == beforeReGanging)

    let didApplyMovement = drag.movePoint(
      in: &value,
      translation: CGSize(width: 16, height: -3),
      plotSize: CGSize(width: 200, height: 100)
    )
    #expect(didApplyMovement)
    for channel in ToneCurveFeature.Channel.allCases {
      #expect(value.point(id: pointID, in: channel) != nil)
    }
  }

  @Test
  func gangedDeleteAndResetAffectEveryLinkedCurve() throws {
    var value = IdentifiedToneCurves()
    let insertedPointID = ToneCurveGangEditing.insertPoint(
      in: &value,
      activeChannel: .blue,
      input: 0.5,
      isGanged: true
    )
    let pointID = try #require(insertedPointID)
    let didMove = ToneCurveGangEditing.offsetPoint(
      in: &value,
      activeChannel: .blue,
      pointID: pointID,
      inputDelta: 0,
      outputDelta: 0.1,
      isGanged: true
    )
    #expect(didMove)

    let didDelete = ToneCurveGangEditing.removePoint(
      from: &value,
      activeChannel: .blue,
      pointID: pointID,
      isGanged: true
    )
    #expect(didDelete)
    for channel in ToneCurveFeature.Channel.allCases {
      #expect(value.point(id: pointID, in: channel) == nil)
    }

    let didMoveWhiteEndpoint = ToneCurveGangEditing.offsetPoint(
      in: &value,
      activeChannel: .blue,
      pointID: .whiteEndpoint,
      inputDelta: 0,
      outputDelta: -0.1,
      isGanged: true
    )
    #expect(didMoveWhiteEndpoint)
    #expect(value.curves.isDefault == false)

    ToneCurveGangEditing.reset(
      &value,
      activeChannel: .blue,
      isGanged: true
    )
    #expect(value == .neutral)
  }

  @Test
  func movedEndpointsDrawHorizontalPlateausInARectangularPlot() throws {
    var curve = ToneCurve()
    curve.movePoint(at: 0, input: 0.2, output: 0.1)
    curve.movePoint(at: 1, input: 0.8, output: 0.9)
    let plotRect = CGRect(x: 20, y: 30, width: 200, height: 100)
    var elements: [Path.Element] = []

    // Path exposes element traversal as a callback, not as a Sequence.
    // swift-format-ignore: ReplaceForEachWithForLoop
    ToneCurvePlotPath.path(curve: curve, plotRect: plotRect).forEach {
      elements.append($0)
    }

    let firstElement = try #require(elements.first)
    let secondElement = try #require(elements.dropFirst().first)
    let penultimateElement = try #require(elements.dropLast().last)
    let lastElement = try #require(elements.last)
    guard case .move(let graphLowerBoundary) = firstElement,
      case .line(let lowerEndpoint) = secondElement,
      case .curve(let upperEndpoint, _, _) = penultimateElement,
      case .line(let graphUpperBoundary) = lastElement
    else {
      Issue.record("Expected moved-endpoint boundary line elements")
      return
    }

    #expect(graphLowerBoundary.y == lowerEndpoint.y)
    #expect(graphLowerBoundary.x == plotRect.minX)
    #expect(graphUpperBoundary.y == upperEndpoint.y)
    #expect(graphUpperBoundary.x == plotRect.maxX)
  }
}

@Suite("Tone Curve point identities")
struct IdentifiedToneCurvesTests {

  @Test
  func identitiesFollowTheirPointsThroughInsertionAndRemoval() {
    var value = IdentifiedToneCurves()
    let upperID = ToneCurvePointID.interior(UUID())
    let lowerID = ToneCurvePointID.interior(UUID())

    let didInsertUpper = value.insertPoint(
      id: upperID,
      input: 0.6,
      output: 0.7,
      in: .red
    )
    let didInsertLower = value.insertPoint(
      id: lowerID,
      input: 0.3,
      output: 0.2,
      in: .red
    )
    #expect(didInsertUpper)
    #expect(didInsertLower)
    #expect(
      value.pointIDs(in: .red) == [.blackEndpoint, lowerID, upperID, .whiteEndpoint]
    )
    #expect(value.point(id: upperID, in: .red) == ToneCurve.Point(input: 0.6, output: 0.7))
    #expect(value.point(id: lowerID, in: .red) == ToneCurve.Point(input: 0.3, output: 0.2))
    #expect(value.pointIDs(in: .y) == [.blackEndpoint, .whiteEndpoint])

    let didRemoveLower = value.removePoint(id: lowerID, in: .red)
    #expect(didRemoveLower)
    #expect(value.pointIDs(in: .red) == [.blackEndpoint, upperID, .whiteEndpoint])
    #expect(value.point(id: upperID, in: .red) == ToneCurve.Point(input: 0.6, output: 0.7))
  }

  @Test
  func endpointsAndDuplicateIdentitiesAreRejected() {
    var value = IdentifiedToneCurves()
    let pointID = ToneCurvePointID.interior(UUID())

    let didInsertEndpoint = value.insertPoint(
      id: .blackEndpoint,
      input: 0.5,
      output: 0.5,
      in: .y
    )
    let didInsertPoint = value.insertPoint(
      id: pointID,
      input: 0.5,
      output: 0.5,
      in: .y
    )
    let didInsertDuplicate = value.insertPoint(
      id: pointID,
      input: 0.8,
      output: 0.8,
      in: .y
    )
    let didRemoveEndpoint = value.removePoint(id: .whiteEndpoint, in: .y)

    #expect(didInsertEndpoint == false)
    #expect(didInsertPoint)
    #expect(didInsertDuplicate == false)
    #expect(didRemoveEndpoint == false)
    #expect(value.pointIDs(in: .y) == [.blackEndpoint, pointID, .whiteEndpoint])
  }

  @Test
  func linkedEditFollowsAPointWhoseIndexDiffersBetweenChannels() throws {
    var value = IdentifiedToneCurves()
    let insertedLinkedID = ToneCurveGangEditing.insertPoint(
      in: &value,
      activeChannel: .y,
      input: 0.6,
      isGanged: true
    )
    let linkedID = try #require(insertedLinkedID)
    // An unlinked point below it moves the linked point's index in Red only.
    let insertedRedID = ToneCurveGangEditing.insertPoint(
      in: &value,
      activeChannel: .red,
      input: 0.3,
      isGanged: false
    )
    _ = try #require(insertedRedID)
    #expect(value.index(of: linkedID, in: .red) == 2)
    #expect(value.index(of: linkedID, in: .green) == 1)

    let didMove = ToneCurveGangEditing.offsetPoint(
      in: &value,
      activeChannel: .green,
      pointID: linkedID,
      inputDelta: 0,
      outputDelta: 0.1,
      isGanged: true
    )

    #expect(didMove)
    for channel in ToneCurveFeature.Channel.allCases {
      let point = try #require(value.point(id: linkedID, in: channel))
      #expect(abs(point.output - 0.7) < 0.000_001)
    }
    #expect(value[.red].points.count == 4)
    #expect(value[.green].points.count == 3)
  }

  @Test
  func curvesWithoutIdentitiesShareInteriorIdentitiesAtTheSameInput() throws {
    var linkedCurve = ToneCurve()
    let linkedIndex = linkedCurve.insertPoint(input: 0.5, output: 0.6)
    _ = try #require(linkedIndex)
    var separateCurve = ToneCurve()
    let separateIndex = separateCurve.insertPoint(input: 0.25, output: 0.3)
    _ = try #require(separateIndex)

    let value = IdentifiedToneCurves(
      curves: ToneCurveFeature.Curves(
        y: linkedCurve,
        red: linkedCurve,
        green: separateCurve
      )
    )

    let yPointIDs = value.pointIDs(in: .y)
    #expect(yPointIDs.count == 3)
    #expect(yPointIDs.first == .blackEndpoint)
    #expect(yPointIDs.last == .whiteEndpoint)
    #expect(value.pointIDs(in: .red) == yPointIDs)
    #expect(value.pointIDs(in: .green)[1] != yPointIDs[1])
    #expect(value.pointIDs(in: .blue) == [.blackEndpoint, .whiteEndpoint])
  }
}

extension ToneCurve {

  /// Moves the white endpoint, the last point, to a new output at Input 1.
  fileprivate mutating func moveWhiteEndpoint(output: Double) {
    movePoint(at: points.count - 1, input: 1, output: output)
  }
}
