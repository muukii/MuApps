import BrightroomEngine
import BrightroomGradingKit
import BrightroomParametric
import BrightroomUI
import CoreGraphics
import CoreImage
import Metal
import SwiftUI
import Testing

@testable import PhotoEditor

/// What the editor renders its adjustments with: GradingKit's calculations,
/// which the model owns and the analysis and the gray point take, and whose
/// kernels this build compiles into GradingKit's framework (the
/// `BrightroomGradingKit` settings in `Tuist/Package.swift`).
@MainActor
struct AdjustmentRenderingTests {

  /// The controls whose adjustment GradingKit calculates; the others keep
  /// Brightroom's calculations.
  private static let calculatedByGradingKit: Set<Adjustment> = [
    .exposure, .highlights, .shadows, .whites, .blacks, .vibrance, .saturation,
    .colorGrading, .texture, .clarity, .dehaze, .grain,
  ]

  /// The window's document, which the gray point writes through the binding.
  @MainActor
  private final class Host {
    var document: ImageEditorDocument

    init(_ document: ImageEditorDocument) {
      self.document = document
    }

    var binding: Binding<ImageEditorDocument> {
      Binding { self.document } set: { self.document = $0 }
    }
  }

  @Test func `The editor renders with GradingKit's calculations by default`() throws {
    var setup = AdjustmentRendering.Setup()
    GradingImplementation().install(into: &setup)
    let model = PhotoEditorModel(documentAtStart: try Fixtures.makeDocument())

    // Renderings compare by their identity, which names each installed
    // calculation with its version and calibration.
    #expect(model.adjustmentRendering == setup.makeRendering())
    #expect(model.adjustmentRendering != .standard)
  }

  /// A missing kernel library, kernel or calibration resource would throw
  /// here, as GradingKit never falls back to another calculation.
  @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil), arguments: Adjustment.allCases)
  func `Each control GradingKit calculates renders otherwise than Brightroom's calculations, and the others the same`(
    _ adjustment: Adjustment
  ) throws {
    let photo = try Self.makePhoto()
    let source = CIImage(cgImage: photo)
    let feature = Self.feature(editing: adjustment, over: source.extent.size)
    let model = PhotoEditorModel(documentAtStart: ImageEditorDocument(source: SourceImage(cgImage: photo)))

    let gradingKit = try Self.pixels(
      of: FeatureRenderer(adjustmentRendering: model.adjustmentRendering).makeImage(from: source, feature: feature)
    )
    let standard = try Self.pixels(
      of: FeatureRenderer(adjustmentRendering: .standard).makeImage(from: source, feature: feature)
    )

    #expect(gradingKit.count == standard.count)
    #expect(gradingKit.allSatisfy { $0.isFinite })
    let difference = zip(gradingKit, standard).map { abs($0 - $1) }.max() ?? 0
    if Self.calculatedByGradingKit.contains(adjustment) {
      #expect(difference > 0.001, "GradingKit's \(adjustment) renders as Brightroom's does.")
    } else {
      // The same Core Image graph, rendered twice, within float rounding.
      #expect(difference < 1e-5, "Brightroom's \(adjustment) renders otherwise with GradingKit installed.")
    }
  }

  @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
  func `The histogram analyses the photo with the model's calculations`() async throws {
    let source = try SourceImage(data: Fixtures.makeJPEG(Self.makePhoto()))
    var document = ImageEditorDocument(source: source)
    document.feature.effects.dehaze = DehazeFeature(amount: 40)
    let previewSource = try await Fixtures.previewSource(of: source)
    let request = PhotoEditorModel.AnalysisRequest(previewSource: previewSource, feature: document.feature)

    func histogram(rendering: AdjustmentRendering) async throws -> OutputAnalysis.Histogram {
      let model = PhotoEditorModel(documentAtStart: document, adjustmentRendering: rendering)
      model.requestAnalysis(request)
      await model.analysisTask?.value
      return try #require(model.analysis?.histogram)
    }
    let gradingKit = try await histogram(rendering: .gradingKit)
    let standard = try await histogram(rendering: .standard)
    let direct = await OutputAnalysis.analyze(
      document.feature,
      over: previewSource,
      adjustmentRendering: .gradingKit
    )

    #expect(gradingKit == direct?.histogram)
    #expect(gradingKit != standard)
  }

  /// The gray point samples the effects before white balance, so an exposure
  /// GradingKit calculates changes the colour it neutralizes.
  @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
  func `A gray point is solved with the model's calculations`() async throws {
    let color = CGColor(srgbRed: 0.42, green: 0.33, blue: 0.24, alpha: 1)
    let source = try SourceImage(data: Fixtures.makeJPEG(Fixtures.makeCGImage(width: 64, height: 48, color: color)))
    var document = ImageEditorDocument(source: source)
    document.feature.effects.exposure = ExposureFeature(ev: 1.5)
    let previewSource = try await Fixtures.previewSource(of: source)
    let point = CGPoint(x: 32, y: 24)

    func solvedBalance(rendering: AdjustmentRendering) async throws -> WhiteBalanceFeature {
      let host = Host(document)
      let model = PhotoEditorModel(documentAtStart: document, adjustmentRendering: rendering)
      model.beginGrayPointSampling()
      model.sampleGrayPoint(atOutputPoint: point, previewSource: previewSource, in: host.binding)
      await model.grayPointTask?.value
      return try #require(host.document.feature.effects.whiteBalance, "No white balance was written.")
    }
    let gradingKit = try await solvedBalance(rendering: .gradingKit)
    let standard = try await solvedBalance(rendering: .standard)
    let direct = try await GrayPoint.solve(
      at: point,
      in: document.feature,
      over: previewSource,
      temperatureRange: -3000...3000,
      tintRange: -100...100,
      adjustmentRendering: .gradingKit
    )
    .get()

    #expect(gradingKit == direct)
    #expect(
      abs(gradingKit.temperature - standard.temperature) > 1 || abs(gradingKit.tint - standard.tint) > 0.5,
      "GradingKit's \(gradingKit) and Brightroom's \(standard)"
    )
  }

  /// On a RAW photo, Exposure is in the pixels the loader develops, so the
  /// histogram measures them; until they are developed, it measures the
  /// exposure the canvas approximates with the model's calculations.
  @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
  func `The histogram of a RAW photo measures the pixels developed with its Exposure`() async throws {
    let source = try Fixtures.makeRAWImage()
    let document = try EditingDocument(
      source: source,
      snapshot: .init(feature: Fixtures.rawPlain, rawDevelopment: RAWDevelopment(exposureEV: 1))
    )
    let model = PhotoEditorModel(documentAtStart: document)
    func previewSource(developedWith development: RAWDevelopment) async throws -> PreviewSource {
      let loader = PreviewSourceLoader(source: source)
      await loader.load(rawDevelopment: development)
      return try #require(loader.previewSource)
    }
    let asShot = try await previewSource(developedWith: RAWDevelopment())
    let developed = try await previewSource(developedWith: RAWDevelopment(exposureEV: 1))

    func histogram(over previewSource: PreviewSource) async throws -> OutputAnalysis.Histogram {
      let feature = model.canvasFeature(of: document, previewSource: previewSource)
      model.requestAnalysis(PhotoEditorModel.AnalysisRequest(previewSource: previewSource, feature: feature))
      await model.analysisTask?.value
      return try #require(model.analysis?.histogram)
    }
    func meanLevel(_ histogram: OutputAnalysis.Histogram) -> Double {
      let bins = histogram.green
      let total = bins.reduce(0) { $0 + Double($1) }
      return bins.indices.reduce(0) { $0 + Double($1) * Double(bins[$1]) } / total
    }
    let shootingSettings = try #require(
      await OutputAnalysis.analyze(Fixtures.rawPlain, over: asShot, adjustmentRendering: model.adjustmentRendering)?.histogram
    )

    // Developed, the pixels carry the exposure, and the feature adds none.
    #expect(model.canvasFeature(of: document, previewSource: developed) == Fixtures.rawPlain)
    let measured = try await histogram(over: developed)
    #expect(measured != shootingSettings)
    #expect(meanLevel(measured) > meanLevel(shootingSettings) + 10, "\(meanLevel(measured)) over \(meanLevel(shootingSettings))")

    // Over pixels the editor saw load with the shooting settings, the
    // exposure is approximated.
    model.previewSourceDidLoad(asShot, rawDevelopment: RAWDevelopment())
    let approximated = try await histogram(over: asShot)
    #expect(meanLevel(approximated) > meanLevel(shootingSettings) + 10, "\(meanLevel(approximated)) over \(meanLevel(shootingSettings))")
  }

  /// A RAW photo's exposure that is not developed yet is drawn as the
  /// development of a demosaiced RAW applies it, a linear gain, although the
  /// editor's calculations replace `ExposureFeature`'s with GradingKit's.
  @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
  func `The approximated RAW exposure is a linear gain under the editor's calculations`() throws {
    let photo = try Self.makePhoto()
    let source = CIImage(cgImage: photo)
    let model = PhotoEditorModel(documentAtStart: ImageEditorDocument(source: SourceImage(cgImage: photo)))
    let renderer = FeatureRenderer(adjustmentRendering: model.adjustmentRendering)

    let original = try Self.pixels(of: source)
    let exposed = try Self.pixels(of: renderer.makeImage(from: source, feature: LinearExposureFeature(ev: 1)))
    let gradingKit = try Self.pixels(of: renderer.makeImage(from: source, feature: ExposureFeature(ev: 1)))

    #expect(exposed.count == original.count)
    // Twice every linear color value, within half-float rounding; alpha is kept.
    var largestError: Float = 0
    var largestDifferenceFromGradingKit: Float = 0
    for index in exposed.indices {
      let expected = index % 4 == 3 ? original[index] : 2 * original[index]
      largestError = max(largestError, abs(exposed[index] - expected) / max(1, expected))
      largestDifferenceFromGradingKit = max(largestDifferenceFromGradingKit, abs(gradingKit[index] - exposed[index]))
    }
    #expect(largestError < 0.002, "Largest relative error \(largestError)")
    #expect(largestDifferenceFromGradingKit > 0.01, "GradingKit's exposure renders as the linear one.")
  }

  /// `adjustment` at a value its control writes, over a whole-image crop of
  /// `size`.
  private static func feature(editing adjustment: Adjustment, over size: CGSize) -> ImageEditorFeature {
    var feature = ImageEditorFeature(
      crop: CropFeature(topLeftRect: CGRect(origin: .zero, size: size), imageSize: size)
    )
    switch adjustment {
    case .colorGrading:
      feature.effects.colorGrading = ColorGradingFeature(
        shadows: .init(hue: 220, saturation: 40),
        highlights: .init(hue: 40, saturation: 30)
      )
    case .grain:
      feature.effects.grain = GrainFeature.CameraRaw(amount: 50, seed: 7)
    case .exposure, .contrast, .highlights, .shadows, .whites, .blacks, .warmth, .tint, .vibrance,
      .saturation, .texture, .clarity, .dehaze, .vignette:
      adjustment.apply(sliderValue: 50, to: &feature)
    }
    return feature
  }

  /// A 96 × 64 photo from dark blue to bright orange, with fine detail
  /// across its middle, so every control has something to change.
  private static func makePhoto() throws -> CGImage {
    let width = 96
    let height = 64
    let sRGB = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(
      CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: sRGB,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
      )
    )
    let gradient = try #require(
      CGGradient(
        colorsSpace: sRGB,
        colors: [
          CGColor(srgbRed: 0.04, green: 0.08, blue: 0.2, alpha: 1),
          CGColor(srgbRed: 0.98, green: 0.78, blue: 0.5, alpha: 1),
        ] as CFArray,
        locations: [0, 1]
      )
    )
    context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: 0), options: [])

    // A checkerboard of 2-pixel squares, for Texture and Clarity.
    context.setFillColor(CGColor(gray: 1, alpha: 0.25))
    for y in stride(from: 24, to: 40, by: 2) {
      for x in stride(from: y / 2 % 2 * 2, to: width, by: 4) {
        context.fill(CGRect(x: x, y: y, width: 2, height: 2))
      }
    }
    return try #require(context.makeImage())
  }

  /// `image`'s pixels as RGBA floats in extended linear Display P3, rendered
  /// in the canvas's working space and format.
  private static func pixels(of image: CIImage) throws -> [Float] {
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3))
    let context = CIContext(options: [
      .workingColorSpace: colorSpace,
      .workingFormat: CIFormat.RGBAh,
      .cacheIntermediates: false,
    ])
    let extent = image.extent
    try #require(extent.isInfinite == false && extent.isEmpty == false, "The output has no extent to read.")
    let width = Int(extent.width)
    var pixels = [Float](repeating: 0, count: width * Int(extent.height) * 4)
    context.render(
      image,
      toBitmap: &pixels,
      rowBytes: width * 4 * MemoryLayout<Float>.size,
      bounds: extent,
      format: .RGBAf,
      colorSpace: colorSpace
    )
    return pixels
  }
}
