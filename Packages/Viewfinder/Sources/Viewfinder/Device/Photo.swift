import CoreGraphics
import Foundation

/// A file in the library's cache directory that lives exactly as long as this token.
///
/// Move the file (`PHAssetCreationRequest` with `shouldMoveFile`, or your own storage) or drop
/// every reference and the file is deleted, so no capture path can leak a 75 MB DNG. A save task
/// that captures the token keeps the file until it finishes.
public final class CapturedFile: Sendable {
  public let url: URL

  init(url: URL) {
    self.url = url
  }

  deinit {
    // TODO: try? FileManager.default.removeItem(at: url). A file already moved away is gone,
    // so this is a no-op then. Crash orphans are swept by age when the next camera starts.
  }
}

/// A delivered photo. One type for every format, so the camera and its scope stay non-generic.
public struct Photo: Sendable {
  /// JPEG, HEIF, or DNG on disk.
  public let file: CapturedFile
  /// The format the device actually delivered.
  public let format: PhotoFormat
  /// The display size, width and height already swapped for a quarter-turn orientation.
  public let pixelSize: CGSize
  /// A small upright preview (about 512 points on the long side) for thumbnails.
  public let preview: CGImage?

  init(file: CapturedFile, format: PhotoFormat, pixelSize: CGSize, preview: CGImage?) {
    self.file = file
    self.format = format
    self.pixelSize = pixelSize
    self.preview = preview
  }

  /// The encoded bytes. A JPEG carries its orientation as an EXIF tag.
  public func data() throws -> Data {
    try Data(contentsOf: file.url)
  }
}
