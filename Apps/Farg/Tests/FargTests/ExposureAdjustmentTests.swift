import BrightroomParametric
import CoreGraphics
import Testing
import ToneCurveCore

@testable import Farg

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
    #expect(neutral.feature.isEnabled == false)

    let adjusted = ExposureAdjustment(ev: 0.5)
    #expect(adjusted.isNeutral == false)
    #expect(adjusted.feature.isEnabled)
    #expect(adjusted.feature.value == 0.5)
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

@Suite("Pre-grade adjustment document order", .serialized)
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
    let pointID = redCurve.insertPoint(input: 0.5, output: 0.65)
    _ = try #require(pointID)
    model.toneCurve = ToneCurveEditorValue(red: redCurve)
    var colorMixer = ColorMixerAdjustment.neutral
    colorMixer[.orange] = ColorMixerBandAdjustment(
      hue: 12,
      saturation: 24,
      luminance: -8
    )
    model.colorMixer = colorMixer
    model.grain.isEnabled = true

    let features = try model.makeRenderRecipe().document.mainTree.features
    #expect(features.count == 6)

    guard case .effect(let firstEffect) = features[0] else {
      Issue.record("Expected White Balance as the first image effect.")
      return
    }
    let whiteBalance = try #require(firstEffect as? TemperatureFeature)
    #expect(whiteBalance.value == 500)
    #expect(whiteBalance.tint == 8)

    guard case .effect(let secondEffect) = features[1] else {
      Issue.record("Expected Exposure as the second image effect.")
      return
    }
    let exposure = try #require(secondEffect as? ExposureFeature)
    #expect(exposure.value == 0.7)

    guard case .effect(let thirdEffect) = features[2] else {
      Issue.record("Expected Tone Curve as the third image effect.")
      return
    }
    let toneCurve = try #require(thirdEffect as? FargToneCurveFeature)
    #expect(toneCurve.isEnabled)
    #expect(toneCurve.value == model.toneCurve)

    guard case .effect(let fourthEffect) = features[3] else {
      Issue.record("Expected Color Mixer as the fourth image effect.")
      return
    }
    let renderedColorMixer = try #require(
      fourthEffect as? FargColorMixerFeature
    )
    #expect(renderedColorMixer.isEnabled)
    #expect(renderedColorMixer.adjustment == colorMixer)

    guard case .effect(let fifthEffect) = features[4] else {
      Issue.record("Expected Color Grade as the fifth image effect.")
      return
    }
    let colorGrade = try #require(
      fifthEffect as? ColorGradePipelineFeature
    )
    #expect(colorGrade.baseLUT?.identifier == lut.id)
    #expect(colorGrade.lookLUT == nil)

    guard case .effect(let sixthEffect) = features[5] else {
      Issue.record("Expected Grain as the sixth image effect.")
      return
    }
    #expect(sixthEffect is FilmGrainFeature)
  }
}
