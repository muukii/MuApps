//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

@preconcurrency import AVFoundation
import CoreMedia
import CoreVideo
import FargMedia
import Foundation

/// Infers a complete catalog color space from explicit movie-track metadata.
///
/// This boundary deliberately avoids camera-model and filename heuristics. A
/// single camera can record several color modes, while a recognized Log
/// transfer identifier directly describes the encoding written into the movie.
nonisolated enum VideoColorSpaceInference {

  /// Inspects the primary video track of a local or remote movie URL.
  ///
  /// - Returns: The single color space proven by every format description, or
  ///   `nil` when the movie lacks sufficient recognized metadata.
  /// - Throws: An asset-loading error, or
  ///   `VideoColorSpaceInferenceError.videoTrackUnavailable` when the asset has
  ///   no video track.
  static func infer(fromMovieAt url: URL) async throws -> ColorSpaceDescriptor? {
    try await infer(from: AVURLAsset(url: url))
  }

  /// Inspects every format description in an asset's primary video track.
  ///
  /// Multiple descriptions can represent differently encoded track segments.
  /// A result is returned only when all of them carry recognized metadata for
  /// the same complete color space.
  static func infer(from asset: AVAsset) async throws -> ColorSpaceDescriptor? {
    guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
      throw VideoColorSpaceInferenceError.videoTrackUnavailable
    }

    let formatDescriptions = try await videoTrack.load(.formatDescriptions)
    try Task.checkCancellation()
    return infer(from: formatDescriptions)
  }

  /// Converts loaded Core Media descriptions without performing asset I/O.
  static func infer(
    from formatDescriptions: [CMFormatDescription]
  ) -> ColorSpaceDescriptor? {
    infer(
      from: formatDescriptions.map {
        VideoMetadata.ColorMetadata(formatDescription: $0)
      }
    )
  }

  /// Converts one set of source-authored color tags into a catalog value.
  ///
  /// Generic primaries, conventional transfer functions, and YCbCr matrices do
  /// not identify a camera Log space on their own. This first registry accepts
  /// only Apple-defined Log transfer identifiers.
  static func infer(
    from colorMetadata: VideoMetadata.ColorMetadata
  ) -> ColorSpaceDescriptor? {
    guard let identifier = colorMetadata.logTransferFunction else {
      return nil
    }

    if identifier
      == (kCMFormatDescriptionLogTransferFunction_AppleLog as String)
    {
      return .Apple.appleLogBT2020
    }
    if identifier == (kCVImageBufferLogTransferFunction_AppleLog2 as String) {
      return .Apple.appleLog2WideGamut
    }
    return nil
  }

  /// Requires complete agreement across one primary track's descriptions.
  private static func infer(
    from colorMetadata: [VideoMetadata.ColorMetadata]
  ) -> ColorSpaceDescriptor? {
    guard
      let firstMetadata = colorMetadata.first,
      let inferredColorSpace = infer(from: firstMetadata)
    else {
      return nil
    }

    guard
      colorMetadata.dropFirst().allSatisfy({
        infer(from: $0) == inferredColorSpace
      })
    else {
      return nil
    }

    return inferredColorSpace
  }
}

/// Failures that prevent movie metadata from reaching the inference boundary.
nonisolated enum VideoColorSpaceInferenceError: LocalizedError, Equatable,
  Sendable
{
  /// The asset does not contain a video track whose metadata can be inspected.
  case videoTrackUnavailable

  var errorDescription: String? {
    switch self {
    case .videoTrackUnavailable:
      return String(localized: "The video track is no longer available.")
    }
  }
}
