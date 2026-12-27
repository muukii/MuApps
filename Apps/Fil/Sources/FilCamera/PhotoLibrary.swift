import Camera
import Foundation
import ImageIO
import Photos

/// Adds finished captures to the photo library. Fil never reads the library,
/// so it only asks for add-only access.
public enum PhotoLibrary {

  public static func requestAddAccess() async -> Bool {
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

  @concurrent public static func save(_ photo: Photo) async throws -> SessionPhoto? {
    // Camera owns the source file. Keep its token through the Photos transaction.
    defer { withExtendedLifetime(photo.file) {} }
    switch photo.format {
    case .heif, .jpeg:
      return try await saveFile(photo.file.url, thumbnail: photo.preview)
    case .appleProRAW:
      let jpeg = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
      defer { try? FileManager.default.removeItem(at: jpeg) }
      try await A11Developer.shared.develop(photo.file.url, to: jpeg)
      let source = CGImageSourceCreateWithURL(jpeg as CFURL, nil)
      let thumbnail = source.flatMap {
        CGImageSourceCreateThumbnailAtIndex($0, 0, [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 256,
        ] as CFDictionary)
      }
      return try await saveFile(jpeg, thumbnail: thumbnail)
    }
  }

  private static func saveFile(_ url: URL, thumbnail: CGImage?) async throws -> SessionPhoto? {
    // Carousel availability must never prevent saving a capture.
    let snapshot = try? SessionPhoto(fileURL: url, thumbnail: thumbnail)
    try await PHPhotoLibrary.shared().performChanges {
      PHAssetCreationRequest.forAsset().addResource(
        with: .photo,
        fileURL: url,
        options: nil
      )
    }
    return snapshot
  }
}
