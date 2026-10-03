@preconcurrency import AVFoundation
import ImageIO

/// Receives one photo request's delegate callbacks and resolves the request's
/// continuation with a `CapturedPhoto`.
///
/// AVFoundation delivers one request's callbacks serially, so the mutable
/// state below is never touched by two callbacks at once.
final class PhotoCaptureProcessor: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {

  private let format: CaptureFormat
  private let continuation: CheckedContinuation<CapturedPhoto, any Error>

  private var fileURL: URL?
  private var previewImage: CGImage?
  private var previewOrientation: CGImagePropertyOrientation = .up
  private var processingError: (any Error)?

  init(
    format: CaptureFormat,
    continuation: CheckedContinuation<CapturedPhoto, any Error>
  ) {
    self.format = format
    self.continuation = continuation
  }

  func photoOutput(
    _ output: AVCapturePhotoOutput,
    didFinishProcessingPhoto photo: AVCapturePhoto,
    error: (any Error)?
  ) {
    if let error {
      processingError = error
      return
    }

    // Writing to disk right away keeps a 48 MP DNG (~75 MB) out of memory
    // while it waits for the photo library, which moves the file.
    guard let data = photo.fileDataRepresentation() else {
      processingError = CaptureError.missingPhotoData
      return
    }
    let fileURL = URL.temporaryDirectory
      .appending(path: UUID().uuidString)
      .appendingPathExtension(photo.isRawPhoto ? "dng" : "heic")
    do {
      try data.write(to: fileURL)
      self.fileURL = fileURL
    } catch {
      processingError = error
      return
    }

    previewImage = photo.previewCGImageRepresentation()
    previewOrientation = photo.imagePropertyOrientation
  }

  func photoOutput(
    _ output: AVCapturePhotoOutput,
    didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
    error: (any Error)?
  ) {
    if let error = error ?? processingError {
      if let fileURL {
        try? FileManager.default.removeItem(at: fileURL)
      }
      continuation.resume(throwing: error)
      return
    }

    guard let fileURL else {
      continuation.resume(throwing: CaptureError.missingPhotoData)
      return
    }

    continuation.resume(
      returning: CapturedPhoto(
        format: format,
        previewImage: previewImage,
        previewOrientation: previewOrientation,
        fileURL: fileURL
      )
    )
  }
}

extension AVCapturePhoto {

  /// RAW and preview buffers stay in sensor orientation; the photo's metadata
  /// records how to rotate them for display.
  fileprivate var imagePropertyOrientation: CGImagePropertyOrientation {
    guard
      let value = metadata[kCGImagePropertyOrientation as String] as? NSNumber,
      let orientation = CGImagePropertyOrientation(rawValue: value.uint32Value)
    else {
      return .up
    }
    return orientation
  }
}
