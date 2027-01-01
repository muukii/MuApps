import BrightroomParametric
import CoreGraphics
import Testing
import ToneCurveUI

@testable import Farg
@testable import FargMedia

@Suite("Exposure adjustment")
struct ExposureAdjustmentTests {

  @Test
  func initializerAndMutationClampToSupportedRange() {
    var adjustment = ExposureAdjustment(ev: 10)
    #expect(adjustment.ev == 2)

    adjustment.ev = -10
    #expect(adjustment.ev == -2)
  }

  @Test
  func neutralStateDisablesItsParametricFeature() {
    let neutral = ExposureAdjustment.neutral
    #expect(neutral.isNeutral)
    #expect(neutral.feature == nil)

    let adjusted = ExposureAdjustment(ev: 0.5)
    #expect(adjusted.isNeutral == false)
    #expect(adjusted.feature == ExposureFeature(ev: 0.5))
  }

  @Test
  func previewRequestIdentityIncludesExposure() {
    let neutral = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .lut("look"),
      libraryRevision: 1,
      exposureEV: 0
    )
    let adjusted = LUTPreviewRequestID(
      sourceID: "source",
      itemID: .lut("look"),
      libraryRevision: 1,
      exposureEV: 0.1
    )

    #expect(neutral != adjusted)
  }

  @Test
  func adjustedOriginalPreviewUsesTheParametricRenderer() async throws {
    let image = try #require(Self.makeSourceImage())
    let source = LUTPreviewSourceImage(id: "exposure-source", image: image)
    let renderer = LUTPreviewRenderer()

    let neutral = try await renderer.render(
      source: source,
      recipe: nil,
      exposure: .neutral,
      libraryRevision: 0
    )
    #expect(neutral === image)

    let adjusted = try await renderer.render(
      source: source,
      recipe: nil,
      exposure: ExposureAdjustment(ev: 1),
      libraryRevision: 0
    )
    #expect(adjusted !== image)
  }

  private static func makeSourceImage() -> CGImage? {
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

@Suite("Pre-grade adjustment feature order", .serialized)
@MainActor
struct ExposureDocumentOrderTests {

  @Test
  func editorPlacesCurveAndMixerBeforeTheFixedColorGrade() throws {
    let fixture = LUTLibraryTestFixture()
    defer { fixture.removeFiles() }
    let library = fixture.library
    let lut = try fixture.importIdentity()
    try library.setColorSpaceContract(
      for: lut.id,
      inputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id,
      outputColorSpaceID: ColorSpaceDescriptor.Standard.rec709Gamma24.id
    )
    defer {
      try? library.setColorSpaceContract(
        for: lut.id,
        inputColorSpaceID: nil,
        outputColorSpaceID: nil
      )
    }
    let model = EditorViewModel(
      library: library,
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: [],
      initialInputConversionMode: .baseLUT,
      initialSelectedBaseLUTID: lut.id
    )
    model.whiteBalance = WhiteBalanceAdjustment(temperature: 500, tint: 8)
    model.exposure = ExposureAdjustment(ev: 0.7)
    var redCurve = ToneCurve()
    let pointIndex = redCurve.insertPoint(input: 0.5, output: 0.65)
    _ = try #require(pointIndex)
    model.toneCurve = IdentifiedToneCurves(
      curves: ToneCurveFeature.Curves(red: redCurve)
    )
    var colorMixer = ColorMixerFeature.Bands.neutral
    colorMixer[.orange] = ColorMixerFeature.BandCorrection(
      hue: 12,
      saturation: 24,
      luminance: -8
    )
    model.colorMixer = colorMixer
    model.grain.isEnabled = true

    let feature = try model.makeRenderRecipe().frame.feature
    #expect(
      FeatureTreeNode.nodes(for: feature).map(\.typeName) == [
        "WhiteBalanceFeature",
        "ExposureFeature",
        "ToneCurveFeature",
        "ColorMixerFeature",
        "ColorGradePipelineFeature",
        "FilmGrainFeature",
      ]
    )

    let whiteBalance = try #require(feature.whiteBalance)
    #expect(whiteBalance.temperature == 500)
    #expect(whiteBalance.tint == 8)

    let exposure = try #require(feature.exposure)
    #expect(exposure.ev == 0.7)

    let toneCurve = try #require(feature.toneCurve)
    #expect(ToneCurveFeature.RenderKey(activeCurves: toneCurve.curves) != nil)
    #expect(toneCurve.curves == model.toneCurve.curves)

    let renderedColorMixer = try #require(feature.colorMixer)
    #expect(renderedColorMixer.bands.isIdentity == false)
    #expect(renderedColorMixer.bands == colorMixer)

    let colorGrade = try #require(feature.colorGrade)
    #expect(colorGrade.baseLUT?.id == lut.id)
    #expect(colorGrade.lookLUT == nil)

    #expect(feature.grain != nil)
  }
}
