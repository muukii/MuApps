import CoreGraphics
import Foundation
import Testing

@testable import Farg
@testable import FargMedia

/// Verifies the built-in display chart and imported Camera Log metadata contract.
@Suite("LUT preview samples")
@MainActor
struct LUTPreviewSampleTests {

  @Test
  func technicalSampleIsAStableUntypedSRGBChart() {
    let sample = LUTPreviewSample.technicalColorChart

    #expect(sample.id == "built-in.color-test")
    #expect(sample.label == "Technical Color Chart")
    #expect(sample.inputColorSpaceID == nil)
    #expect(sample.inputColorSpace == nil)
    #expect(sample.canEdit == false)
  }

  @Test
  func renderedChartCarriesSRGBProfileAndPixelBounds() throws {
    let source = try #require(LUTPreviewSampleLibrary.makePreviewSource())

    #expect(source.id == "preview.technical-color-chart")
    #expect(source.inputColorSpace == nil)
    #expect(source.image.width == 300)
    #expect(source.image.height == 188)
    #expect(max(source.image.width, source.image.height) <= 300)
    let colorSpaceName = try #require(source.image.colorSpace?.name)
    #expect(
      colorSpaceName == CGColorSpace.sRGB
        || colorSpaceName == CGColorSpace.extendedSRGB
    )
  }

  @Test
  func renderedChartContainsNeutralAndSaturatedReferences() throws {
    let source = try #require(LUTPreviewSampleLibrary.makePreviewSource())
    let pixels = try Self.rgba8Pixels(from: source.image)

    #expect(pixels.allSatisfy { $0.alpha == 255 })
    #expect(pixels.contains { $0.red < 8 && $0.green < 8 && $0.blue < 8 })
    #expect(pixels.contains { $0.red > 238 && $0.green > 238 && $0.blue > 238 })
    #expect(pixels.contains { $0.red > 220 && $0.green < 80 && $0.blue < 80 })
    #expect(pixels.contains { $0.green > 200 && $0.red < 100 && $0.blue < 120 })
    #expect(pixels.contains { $0.blue > 220 && $0.red < 100 && $0.green < 130 })
  }

  @Test
  func importedSampleCanDeclareAnExplicitCameraLogInput() {
    let sample = LUTPreviewSample(
      id: "sample",
      label: "Sony reference",
      source: .imported(fileName: "sample.jpg"),
      inputColorSpaceID: ColorSpaceDescriptor.Sony.sLog3SGamut3Cine.id
    )

    #expect(sample.inputColorSpace == .Sony.sLog3SGamut3Cine)
    #expect(sample.hasUnsupportedInputColorSpace == false)
    #expect(sample.canEdit)
  }

  @Test
  func cameraLogInputSurvivesMetadataPersistenceRoundTrip() throws {
    let sample = LUTPreviewSample(
      id: "sample",
      label: "Sony reference",
      source: .imported(fileName: "sample.jpg"),
      inputColorSpaceID: ColorSpaceDescriptor.Sony.sLog3SGamut3Cine.id
    )

    let data = try JSONEncoder().encode(sample)
    let decoded = try JSONDecoder().decode(LUTPreviewSample.self, from: data)

    #expect(decoded == sample)
    #expect(decoded.inputColorSpace == .Sony.sLog3SGamut3Cine)
  }

  @Test
  func removedCameraLogMetadataIsDistinguishableFromUnknownInput() {
    let sample = LUTPreviewSample(
      id: "sample",
      label: "Old reference",
      source: .imported(fileName: "sample.jpg"),
      inputColorSpaceID: "color-space.removed"
    )

    #expect(sample.inputColorSpace == nil)
    #expect(sample.hasUnsupportedInputColorSpace)
  }

  @Test
  func removedCameraLogMetadataFailsClosedDuringSourceLoading() async {
    let sample = LUTPreviewSample(
      id: "sample",
      label: "Old reference",
      source: .builtIn,
      inputColorSpaceID: "color-space.removed"
    )
    let library = LUTPreviewSampleLibrary()

    await #expect(throws: LUTPreviewSampleLibrary.SampleError.self) {
      try await library.loadImage(for: sample)
    }
  }

  private struct RGBA8Pixel {
    var red: UInt8
    var green: UInt8
    var blue: UInt8
    var alpha: UInt8
  }

  /// Normalizes renderer-owned bitmap layout before asserting chart colors.
  private static func rgba8Pixels(from image: CGImage) throws -> [RGBA8Pixel] {
    let width = image.width
    let height = image.height
    let bytesPerRow = width * 4
    var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let bitmapInfo =
      CGImageAlphaInfo.premultipliedLast.rawValue
      | CGBitmapInfo.byteOrder32Big.rawValue

    let context = try #require(
      CGContext(
        data: &bytes,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: colorSpace,
        bitmapInfo: bitmapInfo
      )
    )
    context.interpolationQuality = .none
    context.draw(
      image,
      in: CGRect(x: 0, y: 0, width: width, height: height)
    )

    return stride(from: 0, to: bytes.count, by: 4).map { offset in
      RGBA8Pixel(
        red: bytes[offset],
        green: bytes[offset + 1],
        blue: bytes[offset + 2],
        alpha: bytes[offset + 3]
      )
    }
  }
}
