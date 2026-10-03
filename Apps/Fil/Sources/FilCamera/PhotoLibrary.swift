import Foundation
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

  /// Saves the capture as a single asset: a ProRAW DNG becomes the asset's
  /// primary photo, which Photos presents as RAW, like the system Camera app.
  static func save(_ photo: CapturedPhoto) async throws {
    let fileURL = photo.fileURL
    do {
      try await PHPhotoLibrary.shared().performChanges {
        let options = PHAssetResourceCreationOptions()
        // The library takes over the temporary file instead of copying it.
        options.shouldMoveFile = true
        PHAssetCreationRequest.forAsset().addResource(
          with: .photo,
          fileURL: fileURL,
          options: options
        )
      }
    } catch {
      try? FileManager.default.removeItem(at: fileURL)
      throw error
    }
  }
}
