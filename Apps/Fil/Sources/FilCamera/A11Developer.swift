import BrightroomGradingKit
import BrightroomParametric
import CoreImage
import Foundation
import ImageIO

/// Serialize full-resolution renders to bound peak memory during consecutive captures.
actor A11Developer {

  static let shared = A11Developer()

  private let context = CIContext(options: [
    .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!,
    .workingFormat: CIFormat.RGBAh,
    .cacheIntermediates: false,
  ])
  private let renderer: FeatureRenderer

  init() {
    var setup = AdjustmentRendering.Setup()
    GradingImplementation().install(into: &setup)
    renderer = FeatureRenderer(adjustmentRendering: setup.makeRendering())
  }

  func develop(_ source: URL, to destination: URL) throws {
    guard let raw = CIRAWFilter(imageURL: source) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    if raw.isLuminanceNoiseReductionSupported {
      raw.luminanceNoiseReductionAmount = 0.05
    }
    if raw.isColorNoiseReductionSupported {
      raw.colorNoiseReductionAmount = 0.25
    }
    guard let image = raw.outputImage else {
      throw CocoaError(.fileReadCorruptFile)
    }
    try writeJPEG(image, to: destination)
  }

  func writeJPEG(_ image: CIImage, to destination: URL) throws {
    try context.writeJPEGRepresentation(
      of: graded(image),
      to: destination,
      colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!,
      options: [.init(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.95]
    )
  }

  /// Fixed recipe transcribed from A11.xmp. Curve coordinates use the XMP byte scale.
  private func graded(_ image: CIImage) throws -> CIImage {
    func curve(_ points: [(Double, Double)]) -> ToneCurve {
      ToneCurve(validating: points.map { .init(input: $0.0 / 255, output: $0.1 / 255) })!
    }

    let effects = TupleFeature(
      HighlightsShadowsFeature(highlights: -11, shadows: 30),
      WhitesFeature(amount: -22),
      BlacksFeature(amount: 11),
      TextureFeature(amount: 4),
      ClarityFeature(amount: 4),
      DehazeFeature(amount: 9),
      SaturationFeature(lightroomAmount: 5),
      // Approximate ParametricDarks +14 between the shadow and midtone splits.
      PointCurveFeature(curves: .init(master: curve([(0, 0), (64, 73), (128, 128), (255, 255)]))),
      PointCurveFeature(curves: .init(
        master: curve([(0, 26), (41, 38), (66, 70), (187, 192), (255, 236)]),
        red: curve([(0, 0), (27, 11), (58, 39), (121, 118), (185, 195), (255, 255)]),
        green: curve([(0, 0), (25, 11), (53, 36), (128, 128), (186, 196), (255, 255)]),
        blue: curve([(0, 0), (32, 16), (64, 49), (130, 130), (181, 185), (219, 225), (255, 255)])
      )),
      ColorMixerFeature(bands: .init(
        red: .init(hue: 15, saturation: 13, luminance: -5),
        orange: .init(hue: -14, saturation: 2, luminance: 9),
        yellow: .init(hue: -29, saturation: -29, luminance: -15),
        green: .init(hue: -22, saturation: -33, luminance: 16),
        aqua: .init(hue: 4, saturation: -22, luminance: 17),
        blue: .init(hue: -12, saturation: -13, luminance: 10),
        purple: .init(hue: 3, saturation: -27, luminance: 0),
        magenta: .init(hue: -9, saturation: -31, luminance: 0)
      )),
      SharpenFeature(intensity: 0.4, radius: .absolute(1)),
      VignetteFeature(value: 0.02),
      GrainFeature.CameraRaw(amount: 20, size: 42, roughness: 70)
    )
    return try renderer.makeImage(from: image, feature: effects)
  }
}
