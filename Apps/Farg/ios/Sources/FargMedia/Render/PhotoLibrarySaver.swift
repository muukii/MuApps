//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation
import Photos

/// Saves a movie or a camera still into the user's photo library.
///
/// Photos executes its authorization and change callbacks on framework-owned
/// queues. This utility owns no UI state, so keeping it nonisolated prevents
/// those escaping closures from inheriting the framework's default MainActor
/// isolation and trapping when Photos invokes them off the main queue.
package nonisolated enum PhotoLibrarySaver {

  enum SaveError: LocalizedError {
    case notAuthorized
    var errorDescription: String? {
      "Allow access in Settings to save photos and videos to your photo library."
    }
  }

  package static func save(videoAt url: URL) async throws {
    try await authorize()
    try await PHPhotoLibrary.shared().performChanges {
      PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: nil)
    }
  }

  package static func savePhoto(jpeg: Data) async throws {
    try await authorize()
    try await PHPhotoLibrary.shared().performChanges {
      PHAssetCreationRequest.forAsset().addResource(with: .photo, data: jpeg, options: nil)
    }
  }

  package static func requestAddAccess() async -> Bool {
    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    return status == .authorized || status == .limited
  }

  private static func authorize() async throws {
    guard await requestAddAccess() else { throw SaveError.notAuthorized }
  }
}
