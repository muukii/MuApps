//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Camera
import CoreImage
import CoreMedia
import CoreVideo
import FargMedia
import FargMotionBlur
import ImageIO
@preconcurrency import MetalKit
import SwiftUI

/// The grade shared by the live preview and captured media. A nil Look
/// gives a managed Rec.709 preview using the editor's default conversion.
@MainActor
struct CameraMonitor {
  let recipe: FargFrameRenderRecipe
  private let renderer: FargFrameRenderer

  var look: LUT? { recipe.colorGradePipeline.lookLUT }

  /// Rec.709 is a viewing aid. Only an authored Look adds a second movie.
  var movieRecipe: FargVideoRenderRecipe? {
    guard look != nil else { return nil }
    return FargVideoRenderRecipe(frame: recipe, motionBlur: .disabled)
  }

  init(profile: VideoRecordingProfile, lookID: LUT.ID?, library: any CameraLookLibrary) throws {
    let look = try lookID.map { id in
      guard let lut = library.lut(id: id), lut.collection == .look else {
        throw CameraLookLibraryError.missingLUT
      }
      return lut
    }
    recipe = try FargFrameRenderRecipe(
      input: profile.videoInputColorSpace,
      plan: Self.plan(for: look),
      library: library
    )
    renderer = FargFrameRenderer(
      outputColorSpace: recipe.outputColorSpace?.coreMediaDeliveryColorSpace,
      deliveryMode: recipe.colorGradePipeline.deliveryMode
    )
  }

  /// Use the same input strategy for the live view and the picker's stills.
  static func plan(for look: LUT?) throws -> ColorGradePipelinePlan {
    try ColorGradePipelinePlan(
      inputConversionMode: .daVinciWideGamutIntermediate,
      baseLUT: nil,
      lookLUT: look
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
      guard let monitor, let frame = output?.takeLatestFrame() else { return }
      do {
        let image = try monitor.image(
          from: frame.pixelBuffer,
          orientation: frame.orientation,
          time: frame.presentationTime
        )
        let destination = monitor.recipe.outputColorSpace ?? .rec709
        try surface.present(image, in: view, colorSpace: destination.coreMediaDeliveryColorSpace)
      } catch {
        isPaused = true
        onFailure?(error)
      }
    }
  }
}

/// Subscribe only long enough to get one ungraded frame. Every visible candidate
/// then renders from the same bounded still, independently of live monitoring.
struct CameraPreviewStill: UIViewRepresentable {
  let camera: VideoCameraProxy
  let onCapture: (LUTPreviewSourceImage) -> Void

  final class Surface: UIView {
    var capture: Task<Void, Never>?
  }

  func makeUIView(context: Context) -> Surface {
    let surface = Surface()
    surface.isUserInteractionEnabled = false
    guard let output = camera.makePreviewOutput(for: surface.layer) else { return surface }
    let input = camera.profile.videoInputColorSpace
    surface.capture = Task { [onCapture] in
      for _ in 0..<30 {
        do {
          try await Task.sleep(for: .milliseconds(34))
        } catch {
          return
        }
        guard let frame = output.takeLatestFrame() else { continue }
        let source = CIImage(
          cvPixelBuffer: frame.pixelBuffer,
          options: input == nil ? [:] : [.colorSpace: NSNull()]
        ).oriented(frame.orientation)
        if let still = await Self.makeStill(source, input: input), !Task.isCancelled {
          onCapture(still)
        }
        return
      }
    }
    return surface
  }

  func updateUIView(_ surface: Surface, context: Context) {}

  static func dismantleUIView(_ surface: Surface, coordinator: Void) {
    surface.capture?.cancel()
  }

  @concurrent
  static func makeStill(
    _ source: CIImage, input: ColorSpaceDescriptor?
  ) async -> LUTPreviewSourceImage? {
    let longestEdge = max(source.extent.width, source.extent.height)
    let scale = min(1, CGFloat(LUTPreviewSourceImage.maximumPixelSize) / longestEdge)
    let scaled = source.transformed(by: .init(scaleX: scale, y: scale))
    let bounds = CGRect(
      x: 0, y: 0, width: scaled.extent.width.rounded(), height: scaled.extent.height.rounded()
    )
    let colorSpace = FargVideoOutputColorSpace.rec709.coreMediaDeliveryColorSpace
    // Keep Log code values intact for the thumbnail renderer's input transform.
    guard let prepared = try? FargCIContext.prepareForMaterialization(
      scaled, deliveryMode: input == nil ? .colorManaged : .unmanagedNumeric,
      destinationColorSpace: colorSpace
    ), let image = FargCIContext.shared.createCGImage(
      prepared, from: bounds,
      format: .RGBA8, colorSpace: colorSpace, deferred: false
    ) else { return nil }
    return LUTPreviewSourceImage(id: UUID().uuidString, image: image, inputColorSpace: input)
  }
}
