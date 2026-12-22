import CoreImage
import Foundation
import ImageIO
import Testing

@testable import FilCamera

@Test
func sessionPhotoCanDecodeAfterTemporaryCaptureIsRemoved() async throws {
  let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
  defer { try? FileManager.default.removeItem(at: url) }
  let input = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 800, height: 600))
  try CIContext().writeJPEGRepresentation(
    of: input, to: url, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!
  )
  let capture = CapturedPhoto(
    format: .proRAW, previewImage: nil, previewOrientation: .up, fileURL: url
  )
  let photo = try SessionPhoto(capture)
  try FileManager.default.removeItem(at: url)
  let image = try await photo.image(maxPixelSize: 400)
  #expect(image.width == 400)
  #expect(image.height == 300)
}
