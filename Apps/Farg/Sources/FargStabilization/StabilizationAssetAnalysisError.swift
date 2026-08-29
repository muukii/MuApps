//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreVideo
import Foundation

/// Asset decoding and working-frame failures raised before motion fitting.
///
/// VideoToolbox session failures remain `StabilizationError` so the low-level
/// analyzer's existing hardware contract propagates without translation.
public enum StabilizationAssetAnalysisError: LocalizedError, Equatable, Sendable {
  /// One or both requested working-frame limits are invalid.
  case invalidFrameLimits(
    maximumLongDimension: Int,
    maximumShortDimension: Int
  )

  /// The asset contains no video track that can be analyzed.
  case missingVideoTrack

  /// AVFoundation could not create an asset reader.
  case cannotCreateAssetReader(Int)

  /// AVFoundation rejected the first-video-track decoder output.
  case cannotAddAssetReaderOutput

  /// The configured asset reader could not start decoding.
  case cannotStartAssetReader(Int)

  /// Decoding stopped before the reader reached its completed state.
  case assetReaderFailed(Int)

  /// A decoded video sample did not carry an image buffer.
  case missingDecodedPixelBuffer

  /// Core Video could not create the fixed-geometry analysis frame pool.
  case cannotCreatePixelBufferPool(CVReturn)

  /// Core Video could not allocate a frame from the analysis pool.
  case cannotCreatePixelBuffer(CVReturn)

  public var errorDescription: String? {
    switch self {
    case .invalidFrameLimits(
      let maximumLongDimension,
      let maximumShortDimension
    ):
      return
        "The stabilization analysis limits are invalid "
        + "(\(maximumLongDimension)×\(maximumShortDimension))."
    case .missingVideoTrack:
      return "The source asset does not contain a video track."
    case .cannotCreateAssetReader(let code):
      return "AVFoundation couldn't create a stabilization asset reader (error \(code))."
    case .cannotAddAssetReaderOutput:
      return "AVFoundation couldn't attach the stabilization video decoder."
    case .cannotStartAssetReader(let code):
      return "AVFoundation couldn't start stabilization video decoding (error \(code))."
    case .assetReaderFailed(let code):
      return "AVFoundation couldn't finish stabilization video decoding (error \(code))."
    case .missingDecodedPixelBuffer:
      return "A decoded stabilization sample does not contain an image buffer."
    case .cannotCreatePixelBufferPool(let status):
      return "Core Video couldn't create the stabilization frame pool (status \(status))."
    case .cannotCreatePixelBuffer(let status):
      return "Core Video couldn't create a stabilization frame (status \(status))."
    }
  }
}

/// Geometry failures raised while adapting a plan to Core Image output.
public enum StabilizationRenderError: LocalizedError, Equatable, Sendable {
  /// The supplied Core Image output rectangle cannot represent a finite image.
  case invalidRenderExtent(CoreGraphics.CGRect)

  public var errorDescription: String? {
    switch self {
    case .invalidRenderExtent(let renderExtent):
      return "The stabilization render extent is invalid (\(renderExtent))."
    }
  }
}
