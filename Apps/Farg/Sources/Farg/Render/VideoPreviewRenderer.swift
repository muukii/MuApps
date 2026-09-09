//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AVFoundation
import BrightroomParametric
import CoreImage
import CoreVideo
import FargMotionBlur
import Foundation
@preconcurrency import MetalKit
import QuartzCore

/// Describes how one player-output buffer enters Farg's current-frame graph.
///
/// Raw decoder frames still need their track transform and Preview fitting.
/// Frames emitted by the temporal composition are already display-oriented
/// and fitted, so applying that geometry twice would rotate or soften them.
struct VideoPreviewRenderSource: Equatable, Sendable {

  enum Layout: Equatable, Sendable {
    /// The original decoder geometry and its exact display transform.
    case raw(sourceToDisplayTransform: CGAffineTransform)

    /// A frame already emitted in the final Preview render geometry.
    case displayOriented
  }

  /// Pixel dimensions after the asset track's preferred transform is applied.
  let displaySize: CGSize

  /// Fixed Full-HD-or-smaller canvas used by the Preview feature graph.
  ///
  /// Keeping feature evaluation independent from SwiftUI drawable size
  /// preserves grain scale and every other resolution-sensitive parameter.
  let previewRenderSize: CGSize

  /// Whether the pulled frame still needs source geometry normalization.
  let layout: Layout

  /// Loads the first video track's exact display geometry.
  static func prepareRaw(asset: AVAsset) async throws -> Self {
    guard let track = try await asset.loadTracks(withMediaType: .video).first else {
      throw VideoPreviewRendererError.missingVideoTrack
    }
    let naturalSize = try await track.load(.naturalSize)
    let preferredTransform = try await track.load(.preferredTransform)
    return try resolveRaw(
      naturalSize: naturalSize,
      preferredTransform: preferredTransform
    )
  }

  /// Converts AVFoundation's upper-left track transform into Core Image's
  /// lower-left coordinate system without approximating portrait rotations.
  static func resolveRaw(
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
      throw VideoPreviewRendererError.invalidFrameSize(naturalSize)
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
      throw VideoPreviewRendererError.invalidFrameSize(displaySize)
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
      layout: .raw(
        sourceToDisplayTransform:
          sourceCoordinateFlip
          .concatenating(normalizedTrackTransform)
          .concatenating(destinationCoordinateFlip)
      )
    )
  }

  /// Describes a temporal-composition frame already emitted at Preview size.
  static func displayOriented(
    displaySize: CGSize,
    previewRenderSize: CGSize
  ) -> Self {
    Self(
      displaySize: displaySize,
      previewRenderSize: previewRenderSize,
      layout: .displayOriented
    )
  }

  /// Normalizes a pulled buffer into the fixed feature canvas exactly once.
  func makeFeatureSourceImage(from sourceImage: CIImage) throws -> CIImage {
    let featureExtent = CGRect(origin: .zero, size: previewRenderSize)
    switch layout {
    case .raw(let sourceToDisplayTransform):
      let displayExtent = CGRect(origin: .zero, size: displaySize)
      let displayImage =
        sourceImage
        .transformed(by: sourceToDisplayTransform)
        .cropped(to: displayExtent)
      return try FargVideoRenderPipeline.makePreviewSourceImage(
        displayImage,
        renderExtent: featureExtent
      )
    case .displayOriented:
      return sourceImage.cropped(to: featureExtent)
    }
  }
}

/// Pulls player frames and evaluates Farg's authored current-frame graph.
///
/// Playback may stop producing buffers while paused, so the renderer retains
/// the most recent frame and treats recipe revisions as an independent reason
/// to render. Temporal processing remains upstream on supported devices.
@MainActor
final class VideoPreviewRenderer {

  private struct Configuration {
    let source: VideoPreviewRenderSource
    let documentSource: ParametricDocumentSource
    let sourceColorManagement: MotionBlurSourceColorManagement
    let outputColorSpace: CGColorSpace?
    let deliveryMode: ColorGradePipelineDeliveryMode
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

  /// Attaches one pull output before the item is installed in `AVPlayer`.
  ///
  /// A new output is created for every item because AVFoundation outputs may
  /// belong to only one player item at a time.
  func install(
    item: AVPlayerItem,
    source: VideoPreviewRenderSource,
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
    source: VideoPreviewRenderSource,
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
      deliveryMode: recipe.colorGradePipeline.deliveryMode,
      revision: revision
    )
    didReportRenderingFailure = false
  }

  /// Invalidates the cached frame while preserving its installed geometry.
  ///
  /// This is the paused-edit path: no seek, item replacement, or fresh player
  /// frame is required before the new document can reach the drawable.
  func update(
    recipe: FargVideoRenderRecipe,
    sourceColorInfo: VideoColorInfo
  ) {
    guard let configuration else { return }
    update(
      source: configuration.source,
      recipe: recipe,
      sourceColorInfo: sourceColorInfo
    )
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

    let featureExtent = CGRect(
      origin: .zero,
      size: configuration.source.previewRenderSize
    )
    let fittedSource = try configuration.source.makeFeatureSourceImage(
      from: sourceImage
    )
    let featureImage = try parametricRenderer.makeFrameImage(
      from: fittedSource,
      document: configuration.documentSource.snapshot(),
      renderExtent: featureExtent,
      presentationTime: latestPresentationTime
    )
    let deliveryImage: CIImage
    if let outputColorSpace = configuration.outputColorSpace {
      deliveryImage = try FargCIContext.prepareForMaterialization(
        featureImage,
        deliveryMode: configuration.deliveryMode,
        destinationColorSpace: outputColorSpace
      )
    } else {
      deliveryImage = featureImage
    }
    let renderExtent = CGRect(origin: .zero, size: drawableSize)
    let renderedImage =
      deliveryImage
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
      throw VideoPreviewRendererError.cannotCreateMetalCommand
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
    if let outputColorSpace = recipe.outputColorSpace {
      return outputColorSpace.coreMediaDeliveryColorSpace
    }
    guard sourceColorInfo.isHDR else { return nil }
    return CGColorSpace(name: CGColorSpace.coreMedia709)
      ?? CGColorSpaceCreateDeviceRGB()
  }
}

/// Errors surfaced by Farg's app-owned Preview presentation path.
enum VideoPreviewRendererError: LocalizedError, Equatable, Sendable {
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
      return "Färg couldn't start the Preview renderer."
    case .cannotCreateMetalCommand:
      return "Färg couldn't draw the next Preview frame."
    }
  }
}
