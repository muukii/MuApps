@preconcurrency import AVFoundation
import CoreImage
import Metal
import QuartzCore
import os

/// The delegate queue owns frame timing and rendering. Waiting for GPU completion
/// here lets AVFoundation discard late frames instead of queuing camera buffers.
final class A11Preview: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {

  // Keep the native camera feed until live grading meets the frame budget.
  static let isEnabled = false

  let queue = DispatchQueue(label: "app.muukii.fil.a11-preview", qos: .userInitiated)
  let layer = CAMetalLayer()

  private let context: CIContext
  private let commands: any MTLCommandQueue
  private let colorSpace = CGColorSpace(name: CGColorSpace.displayP3)!
  private var previousTime = CMTime.invalid
  private let logger = Logger(subsystem: "app.muukii.fil", category: "Preview")

  private let show: @MainActor @Sendable (Bool) -> Void

  init?(device: any MTLDevice, show: @escaping @MainActor @Sendable (Bool) -> Void) {
    self.show = show
    guard let commands = device.makeCommandQueue() else { return nil }
    self.commands = commands
    context = CIContext(mtlCommandQueue: commands, options: [
      .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!,
      .workingFormat: CIFormat.RGBAh,
      .cacheIntermediates: false,
    ])
    super.init()
    layer.device = device
    layer.framebufferOnly = false
    layer.colorspace = colorSpace
    layer.opacity = 0
  }

  @MainActor
  func layout(in bounds: CGRect, scale: CGFloat) {
    guard !bounds.isEmpty, scale > 0 else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.frame = bounds
    layer.contentsScale = scale
    layer.drawableSize = CGSize(
      width: (bounds.width * scale).rounded(),
      height: (bounds.height * scale).rounded()
    )
    CATransaction.commit()
  }

  static func frame(from image: CIImage, size: CGSize) throws -> CIImage {
    let portrait = image.oriented(.right)
    let scale = max(size.width / portrait.extent.width, size.height / portrait.extent.height)
    let scaled = portrait.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    let centered = scaled.transformed(by: CGAffineTransform(
      translationX: size.width / 2 - scaled.extent.midX,
      y: size.height / 2 - scaled.extent.midY
    ))
    return try A11Recipe.preview.apply(to: centered.cropped(to: CGRect(origin: .zero, size: size)))
  }

  func captureOutput(
    _ output: AVCaptureOutput,
    didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    let time = sampleBuffer.presentationTimeStamp
    let elapsed = (time - previousTime).seconds
    if elapsed > 0, elapsed < 1 / 30.5 { return }
    previousTime = time

    guard let pixels = sampleBuffer.imageBuffer,
      let drawable = layer.nextDrawable(),
      let command = commands.makeCommandBuffer()
    else { return }

    do {
      // A resize can race with delivery. Always render for the drawable we acquired.
      let size = CGSize(width: drawable.texture.width, height: drawable.texture.height)
      let image = try Self.frame(from: CIImage(cvPixelBuffer: pixels), size: size)
      let destination = CIRenderDestination(mtlTexture: drawable.texture, commandBuffer: command)
      destination.colorSpace = colorSpace
      destination.isFlipped = true
      _ = try context.startTask(toRender: image, to: destination)
      command.present(drawable)
      command.commit()
      command.waitUntilCompleted()
      if let error = command.error { throw error }
      setVisible(true)
    } catch {
      logger.error("A11 preview failed: \(error.localizedDescription)")
      setVisible(false)
    }
  }

  private var visible = false

  private func setVisible(_ value: Bool) {
    guard visible != value else { return }
    visible = value
    Task { @MainActor [show] in show(value) }
  }
}
