import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Applies Tinycurve's delivery contract to an already-rendered square image.
///
/// This type does not select or interpret a crop. iOS and iPadOS provide the
/// result rendered by Brightroom's `EditingStack`; native macOS provides the
/// result from its platform-local crop implementation. The only responsibilities
/// here are exact output sizing, alpha flattening, sRGB conversion, and JPEG
/// encoding.
enum ImageCropOutputProcessor {

  static func makeJPEG(
    from renderedImage: CGImage,
    outputPixelLength: Int,
    compressionQuality: Double
  ) throws -> Data {
    guard
      outputPixelLength > 0,
      renderedImage.width > 0,
      renderedImage.width == renderedImage.height
    else {
      // Rejecting a non-square render prevents this delivery step from hiding
      // an editor/export mismatch by stretching it into the avatar contract.
      throw ImageCropError.outputRenderingFailed
    }

    let colorSpace =
      CGColorSpace(name: CGColorSpace.sRGB)
      ?? CGColorSpaceCreateDeviceRGB()
    let bitmapInfo =
      CGBitmapInfo.byteOrder32Big.rawValue
      | CGImageAlphaInfo.premultipliedLast.rawValue
    guard
      let context = CGContext(
        data: nil,
        width: outputPixelLength,
        height: outputPixelLength,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
      )
    else {
      throw ImageCropError.outputRenderingFailed
    }

    let outputRect = CGRect(
      x: 0,
      y: 0,
      width: outputPixelLength,
      height: outputPixelLength
    )
    // JPEG cannot represent alpha. White makes a transparent render predictable
    // instead of allowing its RGB underlay to become an arbitrary dark fringe.
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(outputRect)
    context.interpolationQuality = .high
    context.draw(renderedImage, in: outputRect)

    guard let outputImage = context.makeImage() else {
      throw ImageCropError.outputRenderingFailed
    }

    let outputData = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(
        outputData,
        UTType.jpeg.identifier as CFString,
        1,
        nil
      )
    else {
      throw ImageCropError.jpegEncodingFailed
    }

    let properties: [CFString: Any] = [
      kCGImageDestinationLossyCompressionQuality:
        compressionQuality.clamped(to: 0...1)
    ]
    CGImageDestinationAddImage(destination, outputImage, properties as CFDictionary)

    guard CGImageDestinationFinalize(destination) else {
      throw ImageCropError.jpegEncodingFailed
    }

    return outputData as Data
  }
}

extension Comparable {
  fileprivate func clamped(to range: ClosedRange<Self>) -> Self {
    min(max(self, range.lowerBound), range.upperBound)
  }
}
