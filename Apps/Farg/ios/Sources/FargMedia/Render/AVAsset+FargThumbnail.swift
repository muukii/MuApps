//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

@preconcurrency import AVFoundation

package extension AVAsset {
  /// Use the same oriented SDR frame in the camera stack and editor strip.
  @concurrent
  func fargThumbnail(size: CGSize) async throws -> CGImage {
    let generator = AVAssetImageGenerator(asset: self)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = size
    generator.dynamicRangePolicy = .forceSDR
    let result = try await generator.image(at: CMTime(seconds: 0.1, preferredTimescale: 600))
    return result.image
  }
}
