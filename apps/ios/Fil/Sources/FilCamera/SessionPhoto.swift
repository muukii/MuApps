import CoreGraphics
import Foundation
import ImageIO

/// A read-only snapshot of a Fil capture. The encoded file remains mapped
/// while the carousel holds it, without reading the user's Photos library.
public struct SessionPhoto: Identifiable, Sendable {
  public let id: URL
  public let thumbnail: CGImage?
  private let data: Data

  init(fileURL: URL, thumbnail: CGImage?) throws {
    self.thumbnail = thumbnail
    id = fileURL
    data = try Data(contentsOf: fileURL, options: .alwaysMapped)
  }

  @concurrent public func image(maxPixelSize: Int) async throws -> CGImage {
    try Task.checkCancellation()
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
      ] as CFDictionary)
    else { throw CocoaError(.fileReadCorruptFile) }
    return image
  }
}
