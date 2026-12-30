import CoreImage
import Foundation
import ImageIO
import Testing

@testable import FilCamera

@Test
func a11RendersFullSizeJPEG() async throws {
  let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
  defer { try? FileManager.default.removeItem(at: url) }
  let image = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 480, height: 320))
  try await A11Developer.shared.writeJPEG(image, to: url)
  let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
  #expect(CGImageSourceGetType(source) as String? == "public.jpeg")
  let result = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
  #expect(result.width == 480)
  #expect(result.height == 320)
}

#if targetEnvironment(simulator)
private var sampleDNG: URL {
  // Simulator tests can reuse Brightroom's original iPhone 12 Pro capture.
  let root = URL(filePath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()
  return root.appending(path: "submodules/Brightroom/Dev/Bundle/Images/AppleRAW_1.DNG")
}

@Test
func developsAppleProRAW() async throws {
  let raw = sampleDNG
  let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
  defer { try? FileManager.default.removeItem(at: url) }
  try await A11Developer.shared.develop(raw, to: url)
  let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
  let result = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
  #expect(result.width == 3024)
  #expect(result.height == 4032)
}

@Test
func exportsLandscape48MPFromScaledProRAW() async throws {
  let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
  defer { try? FileManager.default.removeItem(at: url) }
  let raw = try #require(CIRAWFilter(imageURL: sampleDNG)?.outputImage)
  let image = raw.oriented(.left).transformed(by: CGAffineTransform(scaleX: 2, y: 2))
  try await A11Developer.shared.writeJPEG(image, to: url)
  let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
  let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
  #expect(properties[kCGImagePropertyPixelWidth as String] as? Int == 8064)
  #expect(properties[kCGImagePropertyPixelHeight as String] as? Int == 6048)
}
#endif

@Test
func a11PreviewPreservesUprightFrameAndGradesTones() throws {
  let size = CGSize(width: 1179, height: 1572)
  let extent = CGRect(origin: .zero, size: size)
  let black = CIImage(color: .black).cropped(to: extent.divided(atDistance: size.height / 2, from: .maxYEdge).slice)
  let input = black.composited(over: CIImage(color: .white).cropped(to: extent))
  let result = try A11Recipe.preview.apply(to: input)
  #expect(result.extent == CGRect(origin: .zero, size: size))

  let context = CIContext()
  func sample(at y: CGFloat) -> UInt8 {
    var pixel = [UInt8](repeating: 0, count: 4)
    context.render(
      result, toBitmap: &pixel, rowBytes: 4,
      bounds: CGRect(x: size.width / 2, y: y, width: 1, height: 1),
      format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
    )
    return pixel[0]
  }
  // A11 raises the black point and rolls off the white point.
  let top = sample(at: size.height * 0.75)
  let bottom = sample(at: size.height * 0.25)
  #expect(top > 0)
  #expect(top < bottom)
  #expect(bottom < 255)
}

@Test
func a11ExportsFull48MPJPEG() async throws {
  let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
  defer { try? FileManager.default.removeItem(at: url) }
  let image = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 6048, height: 8064))
  try await A11Developer.shared.writeJPEG(image, to: url)
  let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
  let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
  #expect(properties[kCGImagePropertyPixelWidth as String] as? Int == 6048)
  #expect(properties[kCGImagePropertyPixelHeight as String] as? Int == 8064)
  let thumb = try #require(CGImageSourceCreateThumbnailAtIndex(source, 0, [
    kCGImageSourceCreateThumbnailFromImageAlways: true,
    kCGImageSourceThumbnailMaxPixelSize: 128,
  ] as CFDictionary))
  #expect(thumb.height == 128)
  let preview = CIImage(cgImage: thumb)
  var bytes = [UInt8](repeating: 0, count: thumb.width * thumb.height * 4)
  CIContext().render(
    preview, toBitmap: &bytes, rowBytes: thumb.width * 4, bounds: preview.extent,
    format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
  )
  let red = stride(from: 0, to: bytes.count, by: 4).map { bytes[$0] }
  #expect(red.allSatisfy { (20...235).contains($0) })
}

@Test
func intermediatePreservesRowsAndExtendedColorAcrossPartialTiles() throws {
  let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
  let context = CIContext(options: [.workingColorSpace: space, .workingFormat: CIFormat.RGBAh])
  let extent = CGRect(x: 0, y: 0, width: 537, height: 731)
  let top = CIImage(color: CIColor(red: 1.25, green: 0, blue: 0, colorSpace: space)!)
    .cropped(to: CGRect(x: 0, y: 219, width: 537, height: 512))
  let input = top.composited(over: CIImage(color: .black).cropped(to: extent))
  let output = try A11Intermediate.render(input, context: context)
  #expect(output.extent == extent)
  func red(_ y: Int) -> Float {
    var pixel = [Float](repeating: 0, count: 4)
    context.render(
      output, toBitmap: &pixel, rowBytes: 16,
      bounds: CGRect(x: 536, y: y, width: 1, height: 1),
      format: .RGBAf, colorSpace: space
    )
    return pixel[0]
  }
  #expect(red(0) == 0)
  #expect(red(218) == 0)
  #expect(abs(red(219) - 1.25) < 0.01)
  #expect(abs(red(730) - 1.25) < 0.01)
}
