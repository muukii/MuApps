//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Camera
import CoreImage
import CoreMedia
import CoreVideo
import ImageIO
@preconcurrency import MetalKit
import SwiftUI

/// A display-only grade for the current camera configuration. A nil Look
/// gives a managed Rec.709 preview using the editor's default conversion.
@MainActor
struct CameraMonitor {
  let recipe: FargFrameRenderRecipe
  private let renderer: FargFrameRenderer

  var look: LUT? { recipe.colorGradePipeline.lookLUT }

  init(profile: VideoRecordingProfile, lookID: LUT.ID?, library: LUTLibrary) throws {
    let look = try lookID.map { id in
      guard let lut = library.lut(id: id), lut.collection == .look else {
        throw LUTLibrary.LibraryError.missingLUT
      }
      return lut
    }
    recipe = try FargFrameRenderRecipe(
      input: profile.videoInputColorSpace,
      plan: ColorGradePipelinePlan(
        inputConversionMode: .daVinciWideGamutIntermediate,
        baseLUT: nil,
        lookLUT: look
      ),
      library: library
    )
    renderer = FargFrameRenderer(
      outputColorSpace: recipe.outputColorSpace?.coreMediaDeliveryColorSpace,
      deliveryMode: recipe.colorGradePipeline.deliveryMode
    )
  }

  /// Orient the sensor buffer once, then grade at the same resolution as playback.
  func image(
    from buffer: CVPixelBuffer,
    orientation: CGImagePropertyOrientation,
    time: CMTime
  ) throws -> CIImage {
    let image = recipe.sourceImage(from: buffer).oriented(orientation)
    let size = image.extent.size
    let target = try FargPreviewRenderTarget(sourceDisplaySize: size)
    let extent = CGRect(origin: .zero, size: try target.resolveRenderSize(sourceDisplaySize: size))
    let fitted = try FargPreviewRenderTarget.makePreviewSourceImage(image, renderExtent: extent)
    return try renderer.render(fitted, feature: recipe.feature, extent: extent, time: time)
  }
}

/// Binds a custom reader to the running camera only while monitoring is on.
struct CameraMonitorView: UIViewRepresentable {
  let camera: VideoCameraProxy
  let monitor: CameraMonitor
  let onFailure: @MainActor (any Error) -> Void

  func makeUIView(context: Context) -> Display {
    let view = Display(frame: .zero, device: MTLCreateSystemDefaultDevice())
    view.framebufferOnly = false
    view.preferredFramesPerSecond = 30
    view.backgroundColor = .black
    view.delegate = view
    return view
  }

  func updateUIView(_ view: Display, context: Context) {
    view.monitor = monitor
    view.onFailure = onFailure
    if view.output == nil {
      view.output = camera.makePreviewOutput(for: view.layer)
    }
  }

  static func dismantleUIView(_ view: Display, coordinator: Void) {
    view.isPaused = true
    view.output = nil
  }

  /// Pulls at display cadence. No rendering runs on the capture or writer queue.
  final class Display: MTKView, MTKViewDelegate {
    var output: VideoPreviewOutput?
    var monitor: CameraMonitor?
    var onFailure: (@MainActor (any Error) -> Void)?
    private let surface = FargPreviewSurface()

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
      guard let monitor, let frame = output?.takeLatestFrame(),
        let destination = monitor.recipe.outputColorSpace
      else { return }
      do {
        let image = try monitor.image(
          from: frame.pixelBuffer,
          orientation: frame.orientation,
          time: frame.presentationTime
        )
        try surface.present(image, in: view, colorSpace: destination.coreMediaDeliveryColorSpace)
      } catch {
        isPaused = true
        onFailure?(error)
      }
    }
  }
}
