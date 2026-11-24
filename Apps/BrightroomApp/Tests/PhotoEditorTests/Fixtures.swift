import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

/// Small images, documents and features the tests share, made through
/// Brightroom's public API only, as the app makes them.
enum Fixtures {

  /// A bitmap filled with `color`, 40 × 20 by default.
  static func makeCGImage(
    width: Int = 40,
    height: Int = 20,
    color: CGColor = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
  ) throws -> CGImage {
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
    context.setFillColor(color)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return try #require(context.makeImage())
  }

  /// `image` encoded as a JPEG, with the EXIF `orientation`.
  static func makeJPEG(
    _ image: CGImage,
    orientation: CGImagePropertyOrientation = .up
  ) throws -> Data {
    let data = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
    )
    CGImageDestinationAddImage(
      destination,
      image,
      [
        kCGImagePropertyOrientation: orientation.rawValue,
        // The least loss, so a solid colour decodes as that colour.
        kCGImageDestinationLossyCompressionQuality: 1,
      ] as CFDictionary
    )
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
  }

  /// A 40 × 20 red JPEG whose EXIF orientation turns it sideways (`.right`),
  /// so its oriented size is 20 × 40.
  static func makeRotatedJPEG() throws -> Data {
    try makeJPEG(makeCGImage(), orientation: .right)
  }

  /// The oriented size of `makeRotatedJPEG()`.
  static let rotatedJPEGSize = CGSize(width: 20, height: 40)

  /// A source image of `makeRotatedJPEG()`. Each call loads another image:
  /// source images are equal only to copies of the same load.
  static func makeImage() throws -> SourceImage {
    try SourceImage(data: makeRotatedJPEG())
  }

  /// The crop of the whole of an image of `rotatedJPEGSize`, level and
  /// unturned.
  static var wholeImageCrop: CropFeature {
    CropFeature(topLeftRect: CGRect(origin: .zero, size: rotatedJPEGSize), imageSize: rotatedJPEGSize)
  }

  /// A feature without values over the whole of `makeImage()`: what
  /// `ImageEditorDocument(source:)` starts with.
  static var plain: ImageEditorFeature {
    ImageEditorFeature(crop: wholeImageCrop)
  }

  /// `plain` with an exposure.
  static func exposure(_ value: Double) -> ImageEditorFeature {
    var feature = plain
    feature.effects.exposure = ExposureFeature(ev: value)
    return feature
  }

  /// A document of a new `makeImage()` with `feature`.
  static func makeDocument(
    feature: ImageEditorFeature = plain,
    history: ImageEditorDocument.History = .init()
  ) throws -> ImageEditorDocument {
    EditingDocument(source: try makeImage(), feature: feature, history: history)
  }

  /// The preview source of `source`, prepared as the editor prepares it.
  @MainActor
  static func previewSource(of source: SourceImage) async throws -> PreviewSource {
    let loader = PreviewSourceLoader(source: source)
    await loader.load()
    return try #require(loader.previewSource, "The preview source of a generated image failed to load.")
  }
}
