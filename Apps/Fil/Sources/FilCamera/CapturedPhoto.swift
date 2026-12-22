import CoreGraphics
import Foundation
import ImageIO

/// A finished capture whose file is waiting in the temporary directory to be
/// moved into the photo library.
public struct CapturedPhoto: Sendable {

  public let format: CaptureFormat
  /// A small rendition for the last-capture thumbnail, so the UI never has to
  /// develop the RAW file.
  public let previewImage: CGImage?
  /// How `previewImage` must be rotated to appear upright.
  public let previewOrientation: CGImagePropertyOrientation

  let fileURL: URL
}

/// A read-only snapshot of a Fil capture. The encoded file remains mapped
/// while the carousel holds it, without reading the user's Photos library.
public struct SessionPhoto: Identifiable, Sendable {
  public let id: URL
  public let capture: CapturedPhoto
  private let data: Data

  init(_ capture: CapturedPhoto) throws {
    self.capture = capture
    id = capture.fileURL
    data = try Data(contentsOf: capture.fileURL, options: .alwaysMapped)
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
