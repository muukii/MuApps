//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

#if targetEnvironment(simulator)

  import AVFoundation
  import BrightroomParametric
  import CoreImage
  import CoreVideo
  import FargMotionBlur
  import Foundation
  @preconcurrency import MetalKit
  import QuartzCore

  /// A display-oriented source description for Simulator Preview rendering.
  ///
  /// The iOS 27 Simulator currently rejects an `AVPlayerItem` as soon as any
  /// `AVVideoComposition` is installed. Färg therefore lets the raw player own
  /// only decode, audio, and timing there, while this renderer applies the same
  /// current-frame feature document into an app-owned Metal surface.
  struct SimulatorVideoPreviewSource: Equatable, Sendable {

    /// Pixel dimensions after the asset track's preferred transform is applied.
    let displaySize: CGSize

    /// Fixed Full-HD-or-smaller canvas used by the device Preview compositor.
    ///
    /// Keeping feature evaluation independent from SwiftUI drawable size
    /// preserves grain scale and every other resolution-sensitive parameter.
    let previewRenderSize: CGSize

    /// Maps the decoder's lower-left Core Image coordinates into display space.
    let sourceToDisplayTransform: CGAffineTransform

    /// Loads the first video track's exact display geometry.
    static func prepare(asset: AVAsset) async throws -> Self {
      guard let track = try await asset.loadTracks(withMediaType: .video).first else {
        throw SimulatorVideoPreviewError.missingVideoTrack
      }
      let naturalSize = try await track.load(.naturalSize)
      let preferredTransform = try await track.load(.preferredTransform)
      return try resolve(
        naturalSize: naturalSize,
        preferredTransform: preferredTransform
      )
    }

    /// Converts AVFoundation's upper-left track transform into Core Image's
    /// lower-left coordinate system without approximating portrait rotations.
    static func resolve(
      naturalSize: CGSize,
      preferredTransform: CGAffineTransform
    ) throws -> Self {
      let normalizedSize = CGSize(
        width: naturalSize.width.rounded(),
        height: naturalSize.height.rounded()
      )
      guard
        normalizedSize.width.isFinite,
        normalizedSize.height.isFinite,
        normalizedSize.width > 0,
        normalizedSize.height > 0
      else {
        throw SimulatorVideoPreviewError.invalidFrameSize(naturalSize)
      }

      let sourceRect = CGRect(origin: .zero, size: normalizedSize)
      let transformedRect = sourceRect.applying(preferredTransform)
      let displaySize = CGSize(
        width: abs(transformedRect.width).rounded(),
        height: abs(transformedRect.height).rounded()
      )
      guard
        displaySize.width.isFinite,
        displaySize.height.isFinite,
        displaySize.width > 0,
        displaySize.height > 0
      else {
        throw SimulatorVideoPreviewError.invalidFrameSize(displaySize)
      }

      let normalizedTrackTransform = preferredTransform.concatenating(
        CGAffineTransform(
          translationX: -transformedRect.minX,
          y: -transformedRect.minY
        )
      )
      let sourceCoordinateFlip = CGAffineTransform(
        a: 1,
        b: 0,
        c: 0,
        d: -1,
        tx: 0,
        ty: normalizedSize.height
      )
      let destinationCoordinateFlip = CGAffineTransform(
        a: 1,
        b: 0,
        c: 0,
        d: -1,
        tx: 0,
        ty: displaySize.height
      )

      return Self(
        displaySize: displaySize,
        previewRenderSize: try FargPreviewRenderTarget(
          sourceDisplaySize: displaySize
        ).resolveRenderSize(sourceDisplaySize: displaySize),
        sourceToDisplayTransform:
          sourceCoordinateFlip
          .concatenating(normalizedTrackTransform)
          .concatenating(destinationCoordinateFlip)
      )
    }
  }

  /// Pulls raw player frames and evaluates Färg's authored current-frame graph.
  ///
  /// This type is intentionally Simulator-only. Physical devices continue to
  /// use the custom video compositor so Optical Flow retains decoded temporal
  /// neighbors and Preview remains identical to Export on supported hardware.
  @MainActor
  final class SimulatorVideoPreviewRenderer {

    private struct Configuration {
      let source: SimulatorVideoPreviewSource
      let documentSource: ParametricDocumentSource
      let sourceColorManagement: MotionBlurSourceColorManagement
      let outputColorSpace: CGColorSpace?
      let revision: UInt
    }

    /// Receives a frame-graph failure so `VideoPreviewModel` can expose it using
    /// the same render-state and alert contract as the device compositor.
    var onRenderingFailure: (@MainActor @Sendable (any Error) -> Void)?

    private let ciContext: CIContext
    private let parametricRenderer = ParametricVideoRenderer()
    private var commandQueue: (any MTLCommandQueue)?
    private weak var item: AVPlayerItem?
    private var output: AVPlayerItemVideoOutput?
    private var configuration: Configuration?
    private var latestPixelBuffer: CVPixelBuffer?
    private var latestPresentationTime = CMTime.zero
    private var renderedRevision: UInt?
    private var renderedDrawableSize = CGSize.zero
    private var didReportRenderingFailure = false
    private var revision: UInt = 0

    /// Keeps a cached frame dirty until CAMetalLayer supplies a drawable again.
    ///
    /// This is internal so the integration test can verify the offscreen/
    /// drawable-starvation recovery contract without exposing it from Färg.
    private(set) var needsDrawableRetry = false

    init(ciContext: CIContext = FargCIContext.shared) {
      self.ciContext = ciContext
    }

    /// Attaches one pull output before the raw item is installed in `AVPlayer`.
    ///
    /// A new output is created for every item because AVFoundation outputs may
    /// belong to only one player item at a time.
    func install(
      item: AVPlayerItem,
      source: SimulatorVideoPreviewSource,
      recipe: FargVideoRenderRecipe,
      sourceColorInfo: VideoColorInfo
    ) {
      resetItem()
      let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
      output.suppressesPlayerRendering = true
      item.add(output)
      self.item = item
      self.output = output
      update(
        source: source,
        recipe: recipe,
        sourceColorInfo: sourceColorInfo
      )
    }

    /// Replaces live feature values without replacing the decoder or playhead.
    func update(
      source: SimulatorVideoPreviewSource,
      recipe: FargVideoRenderRecipe,
      sourceColorInfo: VideoColorInfo
    ) {
      revision &+= 1
      let documentSource: ParametricDocumentSource
      if let configuration {
        configuration.documentSource.update(document: recipe.document)
        documentSource = configuration.documentSource
      } else {
        documentSource = ParametricDocumentSource(document: recipe.document)
      }
      configuration = Configuration(
        source: source,
        documentSource: documentSource,
        sourceColorManagement: recipe.sourceColorManagement,
        outputColorSpace: Self.destinationColorSpace(
          recipe: recipe,
          sourceColorInfo: sourceColorInfo
        ),
        revision: revision
      )
      didReportRenderingFailure = false
    }

    /// Detaches decoded-frame state when the editor releases its player item.
    func reset() {
      resetItem()
      configuration = nil
      commandQueue = nil
      revision &+= 1
    }

    /// Draws the next decoded frame, or re-evaluates the last frame after an edit.
    @discardableResult
    func draw(
      in view: MTKView,
      hostTime: CFTimeInterval = CACurrentMediaTime()
    ) throws -> Bool {
      guard
        let output,
        let configuration,
        let device = view.device
      else {
        return false
      }

      let requestedTime = output.itemTime(forHostTime: hostTime)
      var receivedNewFrame = false
      var actualDisplayTime = CMTime.invalid
      if requestedTime.isNumeric,
        output.hasNewPixelBuffer(forItemTime: requestedTime),
        let pixelBuffer = output.copyPixelBuffer(
          forItemTime: requestedTime,
          itemTimeForDisplay: &actualDisplayTime
        )
      {
        latestPixelBuffer = pixelBuffer
        // Grain and any future time-dependent feature must follow the frame's
        // actual VFR presentation time, not the display-link query estimate.
        latestPresentationTime =
          actualDisplayTime.isNumeric ? actualDisplayTime : requestedTime
        receivedNewFrame = true
      }

      guard let pixelBuffer = latestPixelBuffer else { return false }
      let drawableSize = view.drawableSize
      guard
        drawableSize.width.isFinite,
        drawableSize.height.isFinite,
        drawableSize.width > 0,
        drawableSize.height > 0
      else {
        return false
      }
      guard
        receivedNewFrame
          || needsDrawableRetry
          || renderedRevision != configuration.revision
          || renderedDrawableSize != drawableSize
      else {
        return false
      }

      let sourceImage: CIImage
      switch configuration.sourceColorManagement {
      case .automatic:
        sourceImage = CIImage(cvPixelBuffer: pixelBuffer)
      case .unmanaged:
        // Camera-Log kernels must receive the decoder's numeric channel values;
        // Core Image must not interpret the source transfer function first.
        sourceImage = CIImage(
          cvPixelBuffer: pixelBuffer,
          options: [.colorSpace: NSNull()]
        )
      }

      let displayExtent = CGRect(
        origin: .zero,
        size: configuration.source.displaySize
      )
      let displayImage =
        sourceImage
        .transformed(by: configuration.source.sourceToDisplayTransform)
        .cropped(to: displayExtent)
      let featureExtent = CGRect(
        origin: .zero,
        size: configuration.source.previewRenderSize
      )
      let fittedSource = try FargVideoRenderPipeline.makePreviewSourceImage(
        displayImage,
        renderExtent: featureExtent
      )
      let featureImage = try parametricRenderer.makeFrameImage(
        from: fittedSource,
        document: configuration.documentSource.snapshot(),
        renderExtent: featureExtent,
        presentationTime: latestPresentationTime
      )
      let renderExtent = CGRect(origin: .zero, size: drawableSize)
      let renderedImage =
        featureImage
        .transformed(
          by: CGAffineTransform(
            scaleX: drawableSize.width / featureExtent.width,
            y: drawableSize.height / featureExtent.height
          )
        )
        .cropped(to: renderExtent)
      let renderColorSpace =
        configuration.outputColorSpace
        ?? sourceImage.colorSpace
        ?? CVImageBufferGetColorSpace(pixelBuffer)?.takeUnretainedValue()
        ?? CGColorSpace(name: CGColorSpace.itur_709)
        ?? CGColorSpaceCreateDeviceRGB()

      // Drawable starvation is transient (for example while the surface is
      // offscreen or all CAMetalLayer drawables are in flight). Keep the frame
      // dirty and retry on the next display tick instead of failing Preview.
      guard let drawable = view.currentDrawable else {
        needsDrawableRetry = true
        return false
      }

      if commandQueue == nil {
        commandQueue = device.makeCommandQueue()
      }
      guard
        let commandQueue,
        let commandBuffer = commandQueue.makeCommandBuffer()
      else {
        throw SimulatorVideoPreviewError.cannotCreateMetalCommand
      }

      (view.layer as? CAMetalLayer)?.colorspace = renderColorSpace
      ciContext.render(
        renderedImage,
        to: drawable.texture,
        commandBuffer: commandBuffer,
        bounds: renderExtent,
        colorSpace: renderColorSpace
      )
      commandBuffer.present(drawable)
      commandBuffer.commit()
      renderedRevision = configuration.revision
      renderedDrawableSize = drawableSize
      needsDrawableRetry = false
      return true
    }

    /// Converts a draw error into one model failure, avoiding an alert per tick.
    func reportRenderingFailure(_ error: any Error) {
      guard didReportRenderingFailure == false else { return }
      didReportRenderingFailure = true
      onRenderingFailure?(error)
    }

    private func resetItem() {
      if let item, let output {
        item.remove(output)
      }
      item = nil
      output = nil
      latestPixelBuffer = nil
      latestPresentationTime = .zero
      renderedRevision = nil
      renderedDrawableSize = .zero
      needsDrawableRetry = false
      didReportRenderingFailure = false
    }

    /// Resolves only output contracts that require an explicit conversion.
    ///
    /// An SDR pass-through keeps the decoded buffer's complete color space,
    /// including its transfer function. Primaries alone are insufficient to
    /// reconstruct P3 or Rec.2020 video colorimetry. LUT delivery and the
    /// current HDR-to-SDR policy intentionally materialize Core Media Rec.709.
    private static func destinationColorSpace(
      recipe: FargVideoRenderRecipe,
      sourceColorInfo: VideoColorInfo
    ) -> CGColorSpace? {
      if let lutOutputColorSpace = recipe.lutOutputColorSpace {
        return lutOutputColorSpace.coreMediaDeliveryColorSpace
      }
      guard sourceColorInfo.isHDR else { return nil }
      return CGColorSpace(name: CGColorSpace.coreMedia709)
        ?? CGColorSpaceCreateDeviceRGB()
    }
  }

  /// Errors surfaced by the app-owned Simulator Preview path.
  enum SimulatorVideoPreviewError: LocalizedError, Equatable, Sendable {
    case missingVideoTrack
    case invalidFrameSize(CGSize)
    case cannotCreateMetalDevice
    case cannotCreateMetalCommand

    var errorDescription: String? {
      switch self {
      case .missingVideoTrack:
        return "Färg couldn't find a video track for Preview."
      case .invalidFrameSize(let size):
        return "Färg received an invalid Preview frame size (\(size.width)×\(size.height))."
      case .cannotCreateMetalDevice:
        return "Färg couldn't start the Simulator Preview renderer."
      case .cannotCreateMetalCommand:
        return "Färg couldn't draw the next Simulator Preview frame."
      }
    }
  }

#endif
