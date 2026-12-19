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
@Test
func developsAppleProRAW() async throws {
  // Simulator tests can reuse Brightroom's original iPhone 12 Pro capture.
  let root = URL(filePath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  let raw = root.appending(path: "submodules/Brightroom/Dev/Bundle/Images/AppleRAW_1.DNG")
  let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
  defer { try? FileManager.default.removeItem(at: url) }
  try await A11Developer.shared.develop(raw, to: url)
  let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
  let result = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
  #expect(result.width == 3024)
  #expect(result.height == 4032)
}
#endif
