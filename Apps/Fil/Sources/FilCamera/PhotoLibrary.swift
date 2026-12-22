import Foundation
import ImageIO
import Photos

/// Adds finished captures to the photo library. Fil never reads the library,
/// so it only asks for add-only access.
enum PhotoLibrary {

  static func requestAddAccess() async -> Bool {
    let status: PHAuthorizationStatus
    switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
    case .notDetermined:
      status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    case let current:
      status = current
    }

    switch status {
    case .authorized, .limited:
      return true
    case .notDetermined, .denied, .restricted:
      return false
    @unknown default:
      return false
    }
  }

  static func save(_ photo: CapturedPhoto) async throws -> SessionPhoto? {
    var temporaryFiles = [photo.fileURL]
    defer {
      for file in temporaryFiles where FileManager.default.fileExists(atPath: file.path) {
        try? FileManager.default.removeItem(at: file)
      }
    }
    let finished: CapturedPhoto
    switch photo.format {
    case .heif:
      finished = photo
    case .proRAW:
      let jpeg = photo.fileURL.deletingPathExtension().appendingPathExtension("jpg")
      temporaryFiles.append(jpeg)
      try await A11Developer.shared.develop(photo.fileURL, to: jpeg)
      let source = CGImageSourceCreateWithURL(jpeg as CFURL, nil)
      let thumbnail = source.flatMap {
        CGImageSourceCreateThumbnailAtIndex($0, 0, [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 256,
        ] as CFDictionary)
      }
      finished = CapturedPhoto(
        format: photo.format,
        previewImage: thumbnail,
        previewOrientation: .up,
        fileURL: jpeg
      )
    }

    // Carousel availability must never prevent saving a capture.
    let snapshot = try? SessionPhoto(finished)
    try await PHPhotoLibrary.shared().performChanges {
      PHAssetCreationRequest.forAsset().addResource(
        with: .photo,
        fileURL: finished.fileURL,
        options: nil
      )
    }
    return snapshot
  }
}
