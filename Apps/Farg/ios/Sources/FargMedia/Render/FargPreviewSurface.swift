//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreImage
@preconcurrency import MetalKit

/// Presents already graded frames from either the player or the live camera.
/// The frame source owns the clock and decides when to retry a busy drawable.
@MainActor
package final class FargPreviewSurface {
  private let ciContext: CIContext
  private var commandQueue: (any MTLCommandQueue)?

  package init(ciContext: CIContext = FargCIContext.shared) {
    self.ciContext = ciContext
  }

  package func reset() {
    commandQueue = nil
  }

  /// Returns false while the surface is offscreen or all drawables are busy.
  @discardableResult
  package func present(_ image: CIImage, in view: MTKView, colorSpace: CGColorSpace) throws -> Bool {
    let size = view.drawableSize
    guard let device = view.device else { throw VideoPreviewRendererError.cannotCreateMetalDevice }
    guard size.width > 0, size.height > 0,
      let drawable = view.currentDrawable
    else { return false }

    let bounds = CGRect(origin: .zero, size: size)
    let scale = min(size.width / image.extent.width, size.height / image.extent.height)
    let fitted = image.transformed(by: CGAffineTransform(
      a: scale, b: 0, c: 0, d: scale,
      tx: bounds.midX - image.extent.midX * scale,
      ty: bounds.midY - image.extent.midY * scale
    ))
    let renderedImage = fitted.composited(over: CIImage(color: .black)).cropped(to: bounds)

    if commandQueue == nil {
      commandQueue = device.makeCommandQueue()
    }
    guard
      let commandQueue,
      let commandBuffer = commandQueue.makeCommandBuffer()
    else {
      throw VideoPreviewRendererError.cannotCreateMetalCommand
    }

    (view.layer as? CAMetalLayer)?.colorspace = colorSpace
    ciContext.render(
      renderedImage,
      to: drawable.texture,
      commandBuffer: commandBuffer,
      bounds: bounds,
      colorSpace: colorSpace
    )
    commandBuffer.present(drawable)
    commandBuffer.commit()
    return true
  }
}

/// Errors surfaced by Farg's app-owned Preview presentation path.
package enum VideoPreviewRendererError: LocalizedError, Equatable, Sendable {
  case missingVideoTrack
  case invalidFrameSize(CGSize)
  case cannotCreateMetalDevice
  case cannotCreateMetalCommand

  package var errorDescription: String? {
    switch self {
    case .missingVideoTrack:
      return "Couldn't find a video track for Preview."
    case .invalidFrameSize(let size):
      return "Received an invalid Preview frame size (\(size.width)×\(size.height))."
    case .cannotCreateMetalDevice:
      return "Couldn't start the Preview renderer."
    case .cannotCreateMetalCommand:
      return "Couldn't draw the next Preview frame."
    }
  }
}
