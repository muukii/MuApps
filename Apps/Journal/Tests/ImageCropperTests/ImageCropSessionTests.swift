import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import ImageCropper

@MainActor
struct ImageCropSessionTests {

  @Test
  func resultIsSquare512PixelJPEG() async throws {
    let session = try ImageCropSession(
      imageData: makeJPEG(width: 800, height: 400)
    )

    let jpegData = try await session.renderJPEG()
    let imageSource = try #require(
      CGImageSourceCreateWithData(jpegData as CFData, nil)
    )
    let image = try #require(CGImageSourceCreateImageAtIndex(imageSource, 0, nil))

    #expect(image.width == 512)
    #expect(image.height == 512)
  }

  @Test
  func importDoesNotApplyEXIFOrientationMetadata() throws {
    let imageData = try makeJPEG(
      width: 80,
      height: 40,
      orientation: .right
    )

    let session = try ImageCropSession(imageData: imageData)

    #expect(session.sourcePixelSize == CGSize(width: 80, height: 40))
  }

  @Test
  func editorReadinessMatchesThePlatformLoadingBoundary() throws {
    let session = try ImageCropSession(
      imageData: makeJPEG(width: 80, height: 40)
    )

    #if os(iOS)
      // Brightroom publishes readiness after its asynchronous document load.
      #expect(session.isEditorReady == false)
    #else
      // The native macOS editor owns complete geometry from initialization.
      #expect(session.isEditorReady)
    #endif
  }

  @Test
  func outputProcessingRejectsANonSquareEditorRender() throws {
    let source = try #require(
      CGImageSourceCreateWithData(
        makeJPEG(width: 80, height: 40) as CFData,
        nil
      )
    )
    let nonSquareImage = try #require(
      CGImageSourceCreateImageAtIndex(source, 0, nil)
    )

    do {
      _ = try ImageCropOutputProcessor.makeJPEG(
        from: nonSquareImage,
        outputPixelLength: 16,
        compressionQuality: 1
      )
      Issue.record("Expected a non-square editor render to be rejected")
    } catch let error as ImageCropError {
      #expect(error == .outputRenderingFailed)
    }
  }

  @Test
  func outputProcessingFlattensTransparencyOntoWhite() throws {
    let transparentImage = try makeTransparentImage(width: 16, height: 16)

    let jpegData = try ImageCropOutputProcessor.makeJPEG(
      from: transparentImage,
      outputPixelLength: 16,
      compressionQuality: 1
    )
    let averageColor = try averageColor(of: jpegData)

    #expect(averageColor.red > 245)
    #expect(averageColor.green > 245)
    #expect(averageColor.blue > 245)
  }

  #if os(iOS)
    @Test
    func brightroomEditingStackOwnsTheInitialSquareRender() async throws {
      let session = try ImageCropSession(
        imageData: makeJPEG(width: 800, height: 400)
      )

      // No crop editor is mounted. The square is seeded in and rendered by the
      // EditingStack document, proving there is no app-side fallback crop.
      let renderedImage = try await session.brightroomDocument.renderCurrentImage(
        maximumPixelLength: 512
      )

      #expect(renderedImage.width == 400)
      #expect(renderedImage.height == 400)
    }
  #else
    @Test
    func nativeRendererConsumesCropExtentWithATopLeftPixelOrigin() throws {
      let sourceImage = try makeHorizontalBandImage(width: 40, height: 80)
      let topImage = try NativeImageCropRenderer.makeSquareImage(
        from: sourceImage,
        cropRect: CGRect(x: 0, y: 0, width: 40, height: 40)
      )
      let bottomImage = try NativeImageCropRenderer.makeSquareImage(
        from: sourceImage,
        cropRect: CGRect(x: 0, y: 40, width: 40, height: 40)
      )
      let topJPEG = try ImageCropOutputProcessor.makeJPEG(
        from: topImage,
        outputPixelLength: 16,
        compressionQuality: 1
      )
      let bottomJPEG = try ImageCropOutputProcessor.makeJPEG(
        from: bottomImage,
        outputPixelLength: 16,
        compressionQuality: 1
      )

      let topColor = try averageColor(of: topJPEG)
      let bottomColor = try averageColor(of: bottomJPEG)

      #expect(topColor.red > topColor.blue * 2)
      #expect(bottomColor.blue > bottomColor.red * 2)
    }
  #endif

  private func makeJPEG(
    width: Int,
    height: Int,
    orientation: CGImagePropertyOrientation = .up
  ) throws -> Data {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let context = try #require(
      CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )
    )
    context.setFillColor(CGColor(red: 0.15, green: 0.45, blue: 0.8, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try #require(context.makeImage())

    let outputData = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(
        outputData,
        UTType.jpeg.identifier as CFString,
        1,
        nil
      )
    )
    let properties: [CFString: Any] = [
      kCGImagePropertyOrientation: orientation.rawValue
    ]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))

    return outputData as Data
  }

  #if !os(iOS)
    private func makeHorizontalBandImage(width: Int, height: Int) throws -> CGImage {
      let bytesPerRow = width * 4
      var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)

      for y in 0..<height {
        let isTopBand = y < height / 2
        for x in 0..<width {
          let offset = y * bytesPerRow + x * 4
          pixels[offset] = isTopBand ? 255 : 0
          pixels[offset + 1] = 0
          pixels[offset + 2] = isTopBand ? 0 : 255
          pixels[offset + 3] = 255
        }
      }

      let provider = try #require(
        CGDataProvider(data: Data(pixels) as CFData)
      )
      return try #require(
        CGImage(
          width: width,
          height: height,
          bitsPerComponent: 8,
          bitsPerPixel: 32,
          bytesPerRow: bytesPerRow,
          space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGBitmapInfo(
            rawValue:
              CGBitmapInfo.byteOrder32Big.rawValue
              | CGImageAlphaInfo.premultipliedLast.rawValue
          ),
          provider: provider,
          decode: nil,
          shouldInterpolate: false,
          intent: .defaultIntent
        )
      )
    }

  #endif

  private func makeTransparentImage(width: Int, height: Int) throws -> CGImage {
    let context = try #require(
      CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo:
          CGBitmapInfo.byteOrder32Big.rawValue
          | CGImageAlphaInfo.premultipliedLast.rawValue
      )
    )
    context.clear(CGRect(x: 0, y: 0, width: width, height: height))
    return try #require(context.makeImage())
  }

  private func averageColor(
    of imageData: Data
  ) throws -> (red: Double, green: Double, blue: Double) {
    let source = try #require(
      CGImageSourceCreateWithData(imageData as CFData, nil)
    )
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    var pixel = [UInt8](repeating: 0, count: 4)
    try pixel.withUnsafeMutableBytes { buffer in
      let context = try #require(
        CGContext(
          data: buffer.baseAddress,
          width: 1,
          height: 1,
          bitsPerComponent: 8,
          bytesPerRow: 4,
          space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
          bitmapInfo:
            CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        )
      )
      context.interpolationQuality = .high
      context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    return (
      red: Double(pixel[0]),
      green: Double(pixel[1]),
      blue: Double(pixel[2])
    )
  }
}
