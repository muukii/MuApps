import BrightroomParametric
import CoreGraphics
import Foundation
import Testing

@testable import Farg

/// Farg LUT preview identity and reuse with Brightroom curve values.
@Suite("Tone Curve preview caching", .serialized)
struct ToneCurvePreviewCacheTests {

  @Test
  func lutPreviewIdentityUsesActiveCoordinatesAndIgnoresPointUUIDs() throws {
    let firstValue = ToneCurveEditorValue(
      red: try Self.makeCurve(interiors: [(0.25, 0.45), (0.8, 0.7)])
    )
    let equivalentValue = ToneCurveEditorValue(
      red: try Self.makeCurve(interiors: [(0.25, 0.45), (0.8, 0.7)])
    )
    let changedValue = ToneCurveEditorValue(
      red: try Self.makeCurve(interiors: [(0.25, 0.46), (0.8, 0.7)])
    )
    #expect(firstValue != equivalentValue)

    let firstIdentity = try #require(
      ToneCurveRenderIdentity(activeValue: firstValue)
    )
    let equivalentIdentity = try #require(
      ToneCurveRenderIdentity(activeValue: equivalentValue)
    )
    let changedIdentity = try #require(
      ToneCurveRenderIdentity(activeValue: changedValue)
    )
    #expect(firstIdentity == equivalentIdentity)
    #expect(firstIdentity != changedIdentity)

    var diagonalCurve = ToneCurve()
    let diagonalPointID = diagonalCurve.insertPoint(
      input: 0.4,
      output: 0.4
    )
    _ = try #require(diagonalPointID)
    let diagonalValue = ToneCurveEditorValue(red: diagonalCurve)
    #expect(ToneCurveRenderIdentity(activeValue: .neutral) == nil)
    #expect(ToneCurveRenderIdentity(activeValue: diagonalValue) == nil)

    var activeWithDiagonalChannel = firstValue
    activeWithDiagonalChannel.y = diagonalCurve
    let canonicalizedIdentity = try #require(
      ToneCurveRenderIdentity(activeValue: activeWithDiagonalChannel)
    )
    #expect(canonicalizedIdentity == firstIdentity)

    let firstRequest = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .lut("look"),
      libraryRevision: 1,
      exposureEV: 0,
      toneCurveIdentity: firstIdentity
    )
    let equivalentRequest = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .lut("look"),
      libraryRevision: 1,
      exposureEV: 0,
      toneCurveIdentity: equivalentIdentity
    )
    let changedRequest = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .lut("look"),
      libraryRevision: 1,
      exposureEV: 0,
      toneCurveIdentity: changedIdentity
    )
    #expect(firstRequest == equivalentRequest)
    #expect(firstRequest != changedRequest)

    let firstContext = LUTPreviewContextID(
      sourceID: "source",
      libraryRevision: 1,
      toneCurveIdentity: firstIdentity
    )
    let equivalentContext = LUTPreviewContextID(
      sourceID: "source",
      libraryRevision: 1,
      toneCurveIdentity: equivalentIdentity
    )
    let changedContext = LUTPreviewContextID(
      sourceID: "source",
      libraryRevision: 1,
      toneCurveIdentity: changedIdentity
    )
    #expect(firstContext == equivalentContext)
    #expect(firstContext != changedContext)
  }

  @Test
  @MainActor
  func lutPreviewModelsInvalidateOnlyForRenderSignificantCurveChanges()
    throws
  {
    let firstIdentity = try #require(
      ToneCurveRenderIdentity(
        activeValue: ToneCurveEditorValue(
          red: try Self.makeCurve(interiors: [(0.5, 0.7)])
        )
      )
    )
    let equivalentIdentity = try #require(
      ToneCurveRenderIdentity(
        activeValue: ToneCurveEditorValue(
          red: try Self.makeCurve(interiors: [(0.5, 0.7)])
        )
      )
    )
    let changedIdentity = try #require(
      ToneCurveRenderIdentity(
        activeValue: ToneCurveEditorValue(
          red: try Self.makeCurve(interiors: [(0.5, 0.72)])
        )
      )
    )
    let request = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .lut("look"),
      libraryRevision: 1,
      exposureEV: 0,
      toneCurveIdentity: firstIdentity
    )
    let store = LUTPreviewModelStore()
    let model = store.model(for: request.itemID)
    model.fail(requestID: request)
    store.updateContext(
      LUTPreviewContextID(
        sourceID: request.sourceID,
        libraryRevision: request.libraryRevision,
        toneCurveIdentity: firstIdentity
      )
    )

    store.updateContext(
      LUTPreviewContextID(
        sourceID: request.sourceID,
        libraryRevision: request.libraryRevision,
        toneCurveIdentity: equivalentIdentity
      )
    )
    #expect(model.didFail(requestID: request))

    store.updateContext(
      LUTPreviewContextID(
        sourceID: request.sourceID,
        libraryRevision: request.libraryRevision,
        toneCurveIdentity: changedIdentity
      )
    )
    #expect(model.phase == .idle)
    #expect(model.didFail(requestID: request) == false)
  }

  @Test
  func originalLUTPreviewBypassesDiagonalAndCachesEquivalentActiveCurves()
    async throws
  {
    let image = try #require(Self.makePreviewSourceImage())
    let source = LUTPreviewSourceImage(id: "tone-curve-source", image: image)
    let renderer = LUTPreviewRenderer()

    var diagonalCurve = ToneCurve()
    let diagonalPointID = diagonalCurve.insertPoint(
      input: 0.4,
      output: 0.4
    )
    _ = try #require(diagonalPointID)
    let diagonal = try await renderer.render(
      source: source,
      recipe: nil,
      toneCurve: ToneCurveEditorValue(red: diagonalCurve),
      libraryRevision: 0
    )
    #expect(diagonal === image)

    let firstValue = ToneCurveEditorValue(
      red: try Self.makeCurve(interiors: [(0.5, 0.7)])
    )
    let equivalentValue = ToneCurveEditorValue(
      red: try Self.makeCurve(interiors: [(0.5, 0.7)])
    )
    let first = try await renderer.render(
      source: source,
      recipe: nil,
      toneCurve: firstValue,
      libraryRevision: 0
    )
    let equivalent = try await renderer.render(
      source: source,
      recipe: nil,
      toneCurve: equivalentValue,
      libraryRevision: 0
    )

    #expect(first !== image)
    #expect(equivalent === first)
  }

  private static func makeCurve(
    black: Double = 0,
    white: Double = 1,
    interiors: [(Double, Double)]
  ) throws -> ToneCurve {
    var curve = ToneCurve()
    curve.movePoint(id: .blackEndpoint, input: 0, output: black)
    curve.movePoint(id: .whiteEndpoint, input: 1, output: white)
    for (input, output) in interiors {
      let pointID = curve.insertPoint(input: input, output: output)
      _ = try #require(
        pointID,
        "Expected a legal Tone Curve test point at \(input)"
      )
    }
    return curve
  }

  private static func makePreviewSourceImage() -> CGImage? {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard
      let context = CGContext(
        data: nil,
        width: 8,
        height: 8,
        bitsPerComponent: 8,
        bytesPerRow: 8 * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    else {
      return nil
    }
    context.setFillColor(
      CGColor(
        colorSpace: colorSpace,
        components: [0.25, 0.35, 0.45, 1]
      )!
    )
    context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
    return context.makeImage()
  }
}
