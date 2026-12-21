import BrightroomEngine
import BrightroomUI
import CoreGraphics
import Testing

@testable import PhotoEditor

/// A smoke test of the bundle's linking: Brightroom's static modules and its
/// dynamic frameworks load in this hostless macOS bundle.
struct BrightroomLinkingTests {

  @Test
  func documentOfGeneratedImageHasItsPixelSize() throws {
    let source = SourceImage(cgImage: try makeImage(width: 40, height: 30))
    let document = ImageEditorDocument(source: source)

    #expect(document.source.pixelSize == CGSize(width: 40, height: 30))
  }
}

private func makeImage(width: Int, height: Int) throws -> CGImage {
  let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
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
  context.setFillColor(CGColor(red: 0.8, green: 0.5, blue: 0.2, alpha: 1))
  context.fill(CGRect(x: 0, y: 0, width: width, height: height))
  return try #require(context.makeImage())
}
