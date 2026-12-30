//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation
import Photos

/// Saves a movie or a camera still into the user's photo library.
///
/// Photos executes its authorization and change callbacks on framework-owned
/// queues. This utility owns no UI state, so keeping it nonisolated prevents
/// those escaping closures from inheriting the app target's default MainActor
/// isolation and trapping when Photos invokes them off the main queue.
nonisolated enum PhotoLibrarySaver {

  enum SaveError: LocalizedError {
    case notAuthorized
    var errorDescription: String? {
      "Färg isn't allowed to add photos or videos to your photo library."
    }
  }

  static func save(videoAt url: URL) async throws {
    try await authorize()
    try await PHPhotoLibrary.shared().performChanges {
      PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: nil)
    }
  }

  static func savePhoto(jpeg: Data) async throws {
    try await authorize()
    try await PHPhotoLibrary.shared().performChanges {
      PHAssetCreationRequest.forAsset().addResource(with: .photo, data: jpeg, options: nil)
    }
  }

  private static func authorize() async throws {
    let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    guard status == .authorized || status == .limited else {
      throw SaveError.notAuthorized
    }
  }
}
