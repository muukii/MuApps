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
