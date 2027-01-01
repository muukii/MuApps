//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Camera
import CoreImage
import CoreMedia
import FargMedia
import ImageIO
import SwiftUI

/// Subscribes alongside the live preview so a shutter press can read the
/// newest sensor frame without waiting for another display tick.
struct CameraPhotoReader: UIViewRepresentable {
  let camera: VideoCameraProxy
  let model: CameraCaptureModel

  final class Surface: UIView {
    var output: VideoPreviewOutput?
  }

  func makeUIView(context: Context) -> Surface {
    let surface = Surface()
    surface.isUserInteractionEnabled = false
    surface.output = camera.makePreviewOutput(for: surface.layer)
    model.photoOutput = surface.output
    return surface
  }

  func updateUIView(_ view: Surface, context: Context) {}
}

/// A single oriented frame, before the monitor's display-size reduction.
struct CameraPhoto: Sendable {
  let source: CIImage
  let time: CMTime
  let recipe: FargFrameRenderRecipe?
  let isOriginalLog: Bool

  init(frame: VideoPreviewFrame, profile: VideoRecordingProfile, recipe: FargFrameRenderRecipe?) {
    self.recipe = recipe
    time = frame.presentationTime
    isOriginalLog = recipe == nil && profile.videoInputColorSpace != nil
    let image = recipe?.sourceImage(from: frame.pixelBuffer) ?? CIImage(
      cvPixelBuffer: frame.pixelBuffer, options: isOriginalLog ? [.colorSpace: NSNull()] : [:]
    )
    source = image.oriented(frame.orientation)
  }

  @concurrent
  func jpeg() async throws -> Data {
    let destination = FargVideoOutputColorSpace.rec709.coreMediaDeliveryColorSpace
    let image: CIImage
    if let recipe {
      image = try FargFrameRenderer(
        outputColorSpace: destination, deliveryMode: recipe.colorGradePipeline.deliveryMode
      ).render(source, feature: recipe.feature, extent: source.extent, time: time)
    } else {
      // Preserve the flat Log code values when Original is selected.
      image = try FargCIContext.prepareForMaterialization(
        source, deliveryMode: isOriginalLog ? .unmanagedNumeric : .colorManaged,
        destinationColorSpace: destination
      )
    }
    guard let data = FargCIContext.shared.jpegRepresentation(
      of: image,
      colorSpace: destination,
      options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.95]
    ) else {
      throw CocoaError(.fileWriteUnknown)
    }
    return data
  }
}
