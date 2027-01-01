//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreImage
import Foundation

/// The media framework owns the compiled Core Image kernels in both hosts.
nonisolated final class MediaResources {}

/// A shared `CIContext` configured to match Brightroom's still export path
/// (extended-linear Display-P3 working space, half-float working format) so the
/// video preview and export render colors consistently with the rest of
/// Brightroom.
package nonisolated enum FargCIContext {

  /// Linear scene working space shared by video, LUT stills, and custom
  /// analytic color transforms.
  static let workingColorSpace =
    CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
    ?? CGColorSpaceCreateDeviceRGB()

  package static let shared: CIContext = make()

  /// Prepares the completed effect graph for one final materialization.
  ///
  /// Core Image ordinarily converts its working-space result into the render
  /// destination. An Unmanaged LUT has no output encoding to decode, so its
  /// numeric channels already are the values that the next consumer receives.
  /// Matching those values *from* the destination into the working space here
  /// cancels only Core Image's mandatory final conversion and leaves the
  /// stored channels unchanged. Call this after every authored effect.
  package static func prepareForMaterialization(
    _ image: CIImage,
    deliveryMode: ColorGradePipelineDeliveryMode,
    destinationColorSpace: CGColorSpace
  ) throws -> CIImage {
    switch deliveryMode {
    case .colorManaged:
      return image
    case .unmanagedNumeric:
      guard
        let output = image.matchedToWorkingSpace(
          from: destinationColorSpace
        )
      else {
        throw FargCIContextError.cannotPrepareUnmanagedDelivery
      }
      return output.cropped(to: image.extent)
    }
  }

  private static func make() -> CIContext {
    return CIContext(options: [
      .workingFormat: CIFormat.RGBAh,
      .workingColorSpace: Self.workingColorSpace,
      .highQualityDownsample: true,
      .cacheIntermediates: false,
    ])
  }
}

/// Failures while reconciling an explicit grade boundary with Core Image.
nonisolated enum FargCIContextError: LocalizedError {
  /// Core Image could not build the inverse destination transform required to
  /// preserve an Unmanaged result's numeric channels.
  case cannotPrepareUnmanagedDelivery

  var errorDescription: String? {
    switch self {
    case .cannotPrepareUnmanagedDelivery:
      return "Couldn't preserve the Unmanaged LUT output for delivery."
    }
  }
}
