import CoreGraphics
import Testing
import ToneCurveCore

@testable import ToneCurveUI

@Suite("Tone Curve UI interactions")
struct ToneCurveInteractionTests {

  @Test
  func relativeDragUsesEightyPercentPostRecognitionMovement() throws {
    var curve = ToneCurve()
    let insertedPointID = curve.insertPoint(input: 0.4, output: 0.6)
    let pointID = try #require(insertedPointID)
    let point = try #require(curve.point(id: pointID))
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
    let point = try #require(curve.point(id: .blackEndpoint))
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
      id: point.id,
      input: coordinate.input,
      output: coordinate.output
    )

    #expect(abs(curve.points[0].input - 0.08) < 0.000_001)
    #expect(abs(curve.points[0].output - 0.08) < 0.000_001)
  }

  @Test
  func lineInsertionProjectsThePressOntoTheActiveCurve() throws {
    var curve = ToneCurve()
    let controlPointID = curve.insertPoint(input: 0.5, output: 0.8)
    _ = try #require(controlPointID)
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
}
