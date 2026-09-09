import AVFoundation
import BrightroomParametric
import CoreMedia
import CoreVideo
import Foundation
import QuartzCore
import Testing
import ToneCurveCore
import UIKit

@testable import Farg
@testable import FargMotionBlur

#if targetEnvironment(simulator)
  @preconcurrency import MetalKit
#endif

/// Exercises the final LUT delivery transform through Färg's real video
/// composition path without depending on device-only Optical Flow.
@Suite("LUT delivery video composition", .serialized)
struct LUTDeliveryVideoCompositionTests {

  #if targetEnvironment(simulator)

    /// Exercises the exact iOS 27 compatibility boundary: the player item stays
    /// composition-free while Färg's app-owned Metal surface evaluates frames.
    @Test
    @MainActor
    func simulatorPreviewModelRendersWithoutVideoComposition() async throws {
      let fixtureURL = try await NeutralRec709VideoFixture.make(
        size: CGSize(width: 640, height: 360),
        frameCount: 120
      )
      defer { try? FileManager.default.removeItem(at: fixtureURL) }

      let scene = try #require(
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
          .first
      )
      let window = UIWindow(windowScene: scene)
      let viewController = UIViewController()
      let device = try #require(MTLCreateSystemDefaultDevice())
      let metalView = MTKView(
        frame: CGRect(x: 0, y: 0, width: 320, height: 180),
        device: device
      )
      metalView.framebufferOnly = false
      metalView.colorPixelFormat = .bgra8Unorm
      metalView.enableSetNeedsDisplay = true
      metalView.isPaused = true
      viewController.view.addSubview(metalView)
      window.rootViewController = viewController
      window.makeKeyAndVisible()

      let model = VideoPreviewModel()
      let drawDelegate = SimulatorPreviewDrawDelegate(
        renderer: model.previewRenderer
      )
      metalView.delegate = drawDelegate
      defer {
        model.clear()
        window.isHidden = true
      }
      let source = VideoSource(
        photoLibraryAsset: AVURLAsset(url: fixtureURL),
        localIdentifier: "test-visible-photo-library-video"
      )
      model.load(source)
      model.apply(
        recipe: FargVideoRenderRecipe(
          document: EditingDocument(),
          motionBlur: .disabled
        ),
        for: source,
        colorInfo: .sdrRec709
      )

      // Export can claim the renderer before the first track load completes.
      // Resuming the same source must not be blocked by the cancelled prepare's
      // duplicate-work marker.
      model.suspendRendering()
      #expect(model.player.currentItem == nil)
      model.resumeRendering()
      model.apply(
        recipe: FargVideoRenderRecipe(
          document: EditingDocument(),
          motionBlur: .disabled
        ),
        for: source,
        colorInfo: .sdrRec709
      )
      model.play()

      var firstReadyPlaybackTime: CMTime?
      var completedInitialPlayback = false
      for _ in 0..<400 {
        switch model.renderState {
        case .ready:
          #expect(model.isLatestRecipeReady)
          let item = try #require(model.player.currentItem)
          #expect(item.videoComposition == nil)
          metalView.draw()
          if let renderingError = drawDelegate.renderingError {
            throw renderingError
          }
          let currentTime = model.player.currentTime()
          if firstReadyPlaybackTime == nil {
            firstReadyPlaybackTime = currentTime
          }
          if drawDelegate.renderedFrameCount >= 2,
            model.lutPreviewSource != nil,
            let firstReadyPlaybackTime,
            currentTime.seconds >= firstReadyPlaybackTime.seconds + 0.2,
            item.status == .readyToPlay
          {
            completedInitialPlayback = true
            break
          }
        case .failed(let message):
          throw FixtureError.previewModelFailed(message)
        case .empty, .preparing:
          break
        }
        try await Task.sleep(for: .milliseconds(20))
      }
      guard completedInitialPlayback else {
        throw FixtureError.previewDidNotRenderFrame
      }

      model.pause()
      try await Task.sleep(for: .milliseconds(100))
      metalView.draw()
      if let renderingError = drawDelegate.renderingError {
        throw renderingError
      }
      let pausedItem = try #require(model.player.currentItem)
      let pausedTime = model.player.currentTime()
      let frameCountBeforePausedEdit = drawDelegate.renderedFrameCount

      var pausedCurve = ToneCurve()
      let pausedPointID = pausedCurve.insertPoint(input: 0.5, output: 0.75)
      _ = try #require(pausedPointID)
      let pausedEditDocument = EditingDocument(
        mainTree: MainTree(
          features: [
            .effect(
              FargToneCurveFeature(
                value: ToneCurveEditorValue(y: pausedCurve)
              )
            )
          ]
        )
      )
      model.apply(
        recipe: FargVideoRenderRecipe(
          document: pausedEditDocument,
          motionBlur: .disabled
        ),
        for: source,
        colorInfo: .sdrRec709,
        change: .parametricDocument
      )
      #expect(model.player.currentItem === pausedItem)
      #expect(model.player.timeControlStatus == .paused)
      #expect(model.isLatestRecipeReady)

      metalView.draw()
      if let renderingError = drawDelegate.renderingError {
        throw renderingError
      }
      #expect(
        drawDelegate.renderedFrameCount == frameCountBeforePausedEdit + 1,
        "A paused recipe edit did not redraw the cached player frame."
      )
      #expect(
        abs(model.player.currentTime().seconds - pausedTime.seconds) <= 0.01,
        "A paused recipe edit moved the player playhead."
      )

      let drawableUnavailableView = DrawableUnavailableMetalView(
        frame: CGRect(x: 0, y: 0, width: 320, height: 180),
        device: device
      )
      drawableUnavailableView.autoResizeDrawable = false
      drawableUnavailableView.drawableSize = CGSize(width: 320, height: 180)
      model.apply(
        recipe: FargVideoRenderRecipe(
          document: EditingDocument(),
          motionBlur: .disabled
        ),
        for: source,
        colorInfo: .sdrRec709
      )
      #expect(
        try model.previewRenderer.draw(
          in: drawableUnavailableView,
          hostTime: CACurrentMediaTime() + (1 / 60)
        ) == false
      )
      #expect(model.previewRenderer.needsDrawableRetry)
      guard case .ready = model.renderState else {
        throw FixtureError.previewEnteredUnknownState
      }
      let frameCountBeforeDrawableRecovery = drawDelegate.renderedFrameCount
      metalView.draw()
      if let renderingError = drawDelegate.renderingError {
        throw renderingError
      }
      #expect(
        drawDelegate.renderedFrameCount
          == frameCountBeforeDrawableRecovery + 1
      )
      #expect(model.previewRenderer.needsDrawableRetry == false)

      // Export temporarily detaches Preview. Reapplying the same source must
      // reinstall a raw item/output pair rather than updating the old cache.
      model.suspendRendering()
      #expect(model.player.currentItem == nil)
      model.resumeRendering()
      model.apply(
        recipe: FargVideoRenderRecipe(
          document: EditingDocument(),
          motionBlur: .disabled
        ),
        for: source,
        colorInfo: .sdrRec709
      )
      for _ in 0..<200 {
        switch model.renderState {
        case .ready:
          let resumedItem = try #require(model.player.currentItem)
          #expect(resumedItem.videoComposition == nil)
          return
        case .failed(let message):
          throw FixtureError.previewModelFailed(message)
        case .empty, .preparing:
          try await Task.sleep(for: .milliseconds(20))
        }
      }
      throw FixtureError.previewTimedOut
    }

    /// A source task started for current-frame Preview must not revive the
    /// unsupported recipe after Motion Blur is enabled during preparation.
    @Test
    @MainActor
    func simulatorPreparationCannotSilentlyIgnoreMotionBlur() async throws {
      let fixtureURL = try await NeutralRec709VideoFixture.make(
        size: CGSize(width: 640, height: 360),
        frameCount: 120
      )
      defer { try? FileManager.default.removeItem(at: fixtureURL) }

      let source = VideoSource(
        photoLibraryAsset: AVURLAsset(url: fixtureURL),
        localIdentifier: "test-motion-blur-preparation-race"
      )
      let model = VideoPreviewModel()
      defer { model.clear() }
      model.load(source)
      model.apply(
        recipe: FargVideoRenderRecipe(
          document: EditingDocument(),
          motionBlur: .disabled
        ),
        for: source,
        colorInfo: .sdrRec709
      )
      model.apply(
        recipe: FargVideoRenderRecipe(
          document: EditingDocument(),
          motionBlur: MotionBlurSettings(isEnabled: true)
        ),
        for: source,
        colorInfo: .sdrRec709
      )

      guard case .failed = model.renderState else {
        throw FixtureError.previewDidNotRemainFailed
      }
      for _ in 0..<100 {
        if case .ready = model.renderState {
          throw FixtureError.previewDidNotRemainFailed
        }
        #expect(model.player.currentItem == nil)
        try await Task.sleep(for: .milliseconds(20))
      }

      // Turning the unsupported feature back off must start a fresh prepare.
      model.apply(
        recipe: FargVideoRenderRecipe(
          document: EditingDocument(),
          motionBlur: .disabled
        ),
        for: source,
        colorInfo: .sdrRec709
      )
      for _ in 0..<200 {
        switch model.renderState {
        case .ready:
          let item = try #require(model.player.currentItem)
          #expect(item.videoComposition == nil)
          return
        case .failed(let message):
          throw FixtureError.previewModelFailed(message)
        case .empty, .preparing:
          try await Task.sleep(for: .milliseconds(20))
        }
      }
      throw FixtureError.previewTimedOut
    }

  #endif

  /// Covers the editor model's initial load sequence, including its concurrent
  /// LUT-still request, replacement seek, item observation, and autoplay.
  @Test
  @MainActor
  func photoLibraryPreviewModelBecomesReadyForPlayback() async throws {
    let fixtureURL = try await NeutralRec709VideoFixture.make()
    defer { try? FileManager.default.removeItem(at: fixtureURL) }

    let source = VideoSource(
      photoLibraryAsset: AVURLAsset(url: fixtureURL),
      localIdentifier: "test-photo-library-video"
    )
    let model = VideoPreviewModel()
    model.load(source)
    model.apply(
      recipe: FargVideoRenderRecipe(
        document: EditingDocument(),
        motionBlur: .disabled
      ),
      for: source,
      colorInfo: .sdrRec709
    )
    defer { model.clear() }

    var installedItem: AVPlayerItem?
    for _ in 0..<200 {
      if let item = model.player.currentItem {
        installedItem = item
        break
      }
      try await Task.sleep(for: .milliseconds(10))
    }
    let item = try #require(installedItem)
    let output = AVPlayerItemVideoOutput(
      pixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String:
          Int(kCVPixelFormatType_32BGRA)
      ]
    )
    item.add(output)

    for _ in 0..<200 {
      switch model.renderState {
      case .ready:
        #expect(model.isLatestRecipeReady)
        #expect(model.player.currentItem != nil)
        #expect(model.lutPreviewSource != nil)
        for _ in 0..<200 {
          let outputTime = output.itemTime(forHostTime: CACurrentMediaTime())
          if output.hasNewPixelBuffer(forItemTime: outputTime),
            output.copyPixelBuffer(
              forItemTime: outputTime,
              itemTimeForDisplay: nil
            ) != nil
          {
            return
          }
          try await Task.sleep(for: .milliseconds(10))
        }
        throw FixtureError.previewDidNotRenderFrame
      case .failed(let message):
        throw FixtureError.previewModelFailed(message)
      case .empty, .preparing:
        try await Task.sleep(for: .milliseconds(25))
      }
    }
    throw FixtureError.previewTimedOut
  }

  @Test
  func previewAndExportPropagateInputSourceColorManagement() async throws {
    let fixtureURL = try await NeutralRec709VideoFixture.make()
    defer { try? FileManager.default.removeItem(at: fixtureURL) }

    let pipeline = FargVideoRenderPipeline()
    let asset = AVURLAsset(url: fixtureURL)
    let previewSource = try await pipeline.prepareTemporalPreviewSource(
      asset: asset
    )
    let recipes = [
      FargVideoRenderRecipe(
        document: EditingDocument(),
        motionBlur: .disabled
      ),
      FargVideoRenderRecipe(
        document: EditingDocument(),
        motionBlur: .disabled,
        outputColorSpace: .rec709,
        lutInputColorSpace: .Apple.appleLogBT2020,
        usesInputColorTransform: true
      ),
    ]
    let expectedPolicies: [MotionBlurSourceColorManagement] = [
      .automatic,
      .unmanaged,
    ]

    for (recipe, expectedPolicy) in zip(recipes, expectedPolicies) {
      let temporalStage = try pipeline.makeTemporalPreviewStage(
        source: previewSource,
        recipe: recipe,
        colorInfo: .sdrRec709,
        strengthSource: MotionBlurStrengthSource(strength: 0)
      )
      let preview = try pipeline.makeCombinedPreviewRender(
        source: previewSource,
        recipe: recipe,
        colorInfo: .sdrRec709,
        strengthSource: MotionBlurStrengthSource(strength: 0),
        documentSource: ParametricDocumentSource(document: recipe.document)
      )
      let export = try await pipeline.prepare(
        asset: asset,
        recipe: recipe,
        colorInfo: .sdrRec709,
        purpose: .export
      )

      #expect(try sourcePolicy(in: temporalStage.videoComposition) == .unmanaged)
      #expect(try sourcePolicy(in: preview.videoComposition) == expectedPolicy)
      #expect(try sourcePolicy(in: export.videoComposition) == expectedPolicy)
    }
  }

  /// Protects the device Preview boundary: temporal output is cached before
  /// current-frame edits, which are evaluated by `VideoPreviewRenderer`.
  @Test
  func temporalPreviewStageDoesNotBakeTheParametricDocument() async throws {
    let fixtureURL = try await NeutralRec709VideoFixture.make()
    defer { try? FileManager.default.removeItem(at: fixtureURL) }

    var yCurve = ToneCurve()
    let pointID = yCurve.insertPoint(input: 0.55, output: 0.8)
    _ = try #require(pointID)
    let curveDocument = EditingDocument(
      mainTree: MainTree(
        features: [
          .effect(
            FargToneCurveFeature(
              value: ToneCurveEditorValue(y: yCurve)
            )
          )
        ]
      )
    )
    let recipe = FargVideoRenderRecipe(
      document: curveDocument,
      motionBlur: .disabled
    )
    let pipeline = FargVideoRenderPipeline()
    let source = try await pipeline.prepareTemporalPreviewSource(
      asset: AVURLAsset(url: fixtureURL)
    )
    let temporalStage = try pipeline.makeTemporalPreviewStage(
      source: source,
      recipe: recipe,
      colorInfo: .sdrRec709,
      strengthSource: MotionBlurStrengthSource(strength: 0)
    )
    let completePreview = try pipeline.makeCombinedPreviewRender(
      source: source,
      recipe: recipe,
      colorInfo: .sdrRec709,
      strengthSource: MotionBlurStrengthSource(strength: 0),
      documentSource: ParametricDocumentSource(document: curveDocument)
    )
    let temporalStageAsRender = PreparedFargVideoRender(
      asset: temporalStage.asset,
      videoComposition: temporalStage.videoComposition,
      outputColorInfo: .sdrRec709
    )

    let temporalLuma = try await EncoderFacingLuma.read(
      from: temporalStageAsRender
    )
    let completeLuma = try await EncoderFacingLuma.read(from: completePreview)
    #expect(
      completeLuma >= temporalLuma + 8,
      "The temporal-only stage unexpectedly baked the active tone curve."
    )
  }

  /// Proves that the real current-frame video-composition route evaluates an
  /// active curve identically for realtime Preview and source-sized Export.
  @Test
  func previewAndExportApplyTheSameNonNeutralToneCurvePixels() async throws {
    let fixtureURL = try await NeutralRec709VideoFixture.make()
    defer { try? FileManager.default.removeItem(at: fixtureURL) }

    var yCurve = ToneCurve()
    let pointID = yCurve.insertPoint(input: 0.55, output: 0.8)
    _ = try #require(pointID)
    let curveDocument = EditingDocument(
      mainTree: MainTree(
        features: [
          .effect(
            FargToneCurveFeature(
              value: ToneCurveEditorValue(y: yCurve)
            )
          )
        ]
      )
    )
    let curveRecipe = FargVideoRenderRecipe(
      document: curveDocument,
      motionBlur: .disabled
    )
    let neutralRecipe = FargVideoRenderRecipe(
      document: EditingDocument(),
      motionBlur: .disabled
    )
    let pipeline = FargVideoRenderPipeline()
    let asset = AVURLAsset(url: fixtureURL)
    let previewSource = try await pipeline.prepareTemporalPreviewSource(
      asset: asset
    )
    let preview = try pipeline.makeCombinedPreviewRender(
      source: previewSource,
      recipe: curveRecipe,
      colorInfo: .sdrRec709,
      strengthSource: MotionBlurStrengthSource(strength: 0),
      documentSource: ParametricDocumentSource(document: curveDocument)
    )
    let export = try await pipeline.prepare(
      asset: asset,
      recipe: curveRecipe,
      colorInfo: .sdrRec709,
      purpose: .export
    )
    let neutralPreview = try pipeline.makeCombinedPreviewRender(
      source: previewSource,
      recipe: neutralRecipe,
      colorInfo: .sdrRec709,
      strengthSource: MotionBlurStrengthSource(strength: 0),
      documentSource: ParametricDocumentSource(
        document: neutralRecipe.document
      )
    )

    let previewLuma = try await EncoderFacingLuma.read(from: preview)
    let exportLuma = try await EncoderFacingLuma.read(from: export)
    let neutralLuma = try await EncoderFacingLuma.read(from: neutralPreview)

    #expect(abs(previewLuma - exportLuma) <= 1)
    #expect(
      previewLuma >= neutralLuma + 8,
      "The active curve did not materially brighten the rendered video frame."
    )
  }

  @Test
  func previewAndExportApplyOneCoreMediaDeliveryTransform() async throws {
    let fixtureURL = try await NeutralRec709VideoFixture.make()
    defer {
      try? FileManager.default.removeItem(at: fixtureURL)
    }

    let asset = AVURLAsset(url: fixtureURL)
    let recipe = FargVideoRenderRecipe(
      document: ConstantRec709ColorCubeFixture.document,
      motionBlur: .disabled,
      outputColorSpace: .rec709
    )
    let pipeline = FargVideoRenderPipeline()
    let previewSource = try await pipeline.prepareTemporalPreviewSource(
      asset: asset
    )
    let preview = try pipeline.makeCombinedPreviewRender(
      source: previewSource,
      recipe: recipe,
      colorInfo: .sdrRec709,
      strengthSource: MotionBlurStrengthSource(strength: 0),
      documentSource: ParametricDocumentSource(document: recipe.document)
    )
    let export = try await pipeline.prepare(
      asset: asset,
      recipe: recipe,
      colorInfo: .sdrRec709,
      purpose: .export
    )
    let masteringReference = try makeMasteringReference(
      source: previewSource,
      recipe: recipe
    )

    let previewLuma = try await EncoderFacingLuma.read(from: preview)
    let exportLuma = try await EncoderFacingLuma.read(from: export)
    let masteringLuma = try await EncoderFacingLuma.read(
      from: masteringReference
    )
    let expectedDeliveryLuma = Self.expectedDeliveryLuma(
      fromMasteringLuma: masteringLuma
    )

    #expect(preview.outputColorInfo == .sdrRec709)
    #expect(export.outputColorInfo == .sdrRec709)
    #expect(abs(previewLuma - exportLuma) <= 1)

    // Derive the one-pass expectation from the same LUT graph materialized in
    // its Gamma-2.4 mastering space. This keeps cube interpolation and source
    // decoding outside the delivery assertion.
    #expect(
      abs(previewLuma - expectedDeliveryLuma) <= 2,
      """
      The video composition did not apply exactly one Core Media delivery transform.
      mastering Y': \(masteringLuma)
      expected delivery Y': \(expectedDeliveryLuma)
      preview Y': \(previewLuma)
      export Y': \(exportLuma)
      """
    )
  }

  @Test
  func previewAndExportPreserveUnmanagedGradeOutputValues() async throws {
    let fixtureURL = try await NeutralRec709VideoFixture.make()
    defer { try? FileManager.default.removeItem(at: fixtureURL) }

    let asset = AVURLAsset(url: fixtureURL)
    let recipe = FargVideoRenderRecipe(
      document: UnmanagedConstantColorGradeFixture.document,
      motionBlur: .disabled,
      outputColorSpace: .rec709,
      colorGradePipeline: UnmanagedConstantColorGradeFixture.plan
    )
    let pipeline = FargVideoRenderPipeline()
    let previewSource = try await pipeline.prepareTemporalPreviewSource(
      asset: asset
    )
    let preview = try pipeline.makeCombinedPreviewRender(
      source: previewSource,
      recipe: recipe,
      colorInfo: .sdrRec709,
      strengthSource: MotionBlurStrengthSource(strength: 0),
      documentSource: ParametricDocumentSource(document: recipe.document)
    )
    let export = try await pipeline.prepare(
      asset: asset,
      recipe: recipe,
      colorInfo: .sdrRec709,
      purpose: .export
    )

    let previewLuma = try await EncoderFacingLuma.read(from: preview)
    let exportLuma = try await EncoderFacingLuma.read(from: export)

    #expect(abs(previewLuma - exportLuma) <= 1)
    #expect(
      (69.0...72.0).contains(previewLuma),
      "Unmanaged 0.25 output was color-matched before delivery: \(previewLuma)"
    )
  }

  /// Builds the same current-frame graph with its Rec.709 mastering destination
  /// so the delivery assertion has an independent, pre-compensation baseline.
  private func makeMasteringReference(
    source: PreparedMotionBlurSource,
    recipe: FargVideoRenderRecipe
  ) throws -> PreparedFargVideoRender {
    let renderer = ParametricVideoRenderer()
    let composition = try MotionBlurVideoCompositionBuilder(
      ciContext: FargCIContext.shared
    )
    .makeVideoComposition(
      source: source,
      mode: .currentFrame,
      renderTarget: .source,
      outputColorProperties:
        VideoColorInfo.sdrRec709.motionBlurOutputColorProperties,
      outputColorSpace:
        FargVideoOutputColorSpace.rec709.lutResultColorSpace
    ) { image, renderExtent, compositionTime in
      try renderer.makeFrameImage(
        from: image,
        document: recipe.document,
        renderExtent: renderExtent,
        presentationTime: compositionTime
      )
    }
    return PreparedFargVideoRender(
      asset: source.asset,
      videoComposition: composition,
      outputColorInfo: .sdrRec709
    )
  }

  /// Converts an encoder-facing video-range neutral value through the pure
  /// Gamma-2.4 to Core Media Gamma-1.961 delivery relationship.
  private static func expectedDeliveryLuma(
    fromMasteringLuma masteringLuma: Double
  ) -> Double {
    let normalizedMastering = (masteringLuma - 16) / 219
    let normalizedDelivery = pow(
      normalizedMastering,
      2.4 / 1.961
    )
    return 16 + normalizedDelivery * 219
  }

  private func sourcePolicy(
    in composition: AVVideoComposition
  ) throws -> MotionBlurSourceColorManagement {
    let instruction = try #require(
      composition.instructions.first as? MotionBlurCompositionInstruction
    )
    return instruction.sourceColorManagement
  }
}

#if targetEnvironment(simulator)

  /// Drives the test through MTKView's drawable lifecycle, matching the editor
  /// surface instead of presenting the same cached drawable more than once.
  @MainActor
  private final class SimulatorPreviewDrawDelegate: NSObject, MTKViewDelegate {

    let renderer: VideoPreviewRenderer
    private(set) var renderedFrameCount = 0
    private(set) var renderingError: (any Error)?

    init(renderer: VideoPreviewRenderer) {
      self.renderer = renderer
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
      do {
        if try renderer.draw(
          in: view,
          hostTime: CACurrentMediaTime() + (1 / 60)
        ) {
          renderedFrameCount += 1
        }
      } catch {
        renderingError = error
      }
    }
  }

  /// Deterministically models an offscreen or drawable-starved Metal surface.
  @MainActor
  private final class DrawableUnavailableMetalView: MTKView {

    override var currentDrawable: (any CAMetalDrawable)? { nil }
  }

#endif

/// A short tagged Rec.709 movie whose neutral midtone makes zero, one, and two
/// delivery transforms distinguishable at the encoder-facing pixel buffer.
private enum NeutralRec709VideoFixture {

  static let encodedSize = CGSize(width: 64, height: 64)
  private static let frameDuration = CMTime(value: 1, timescale: 30)
  private static let frameCount = 4

  static func make(
    size: CGSize = encodedSize,
    frameCount: Int = frameCount
  ) async throws -> URL {
    let outputURL = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("mov")
    let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: Int(size.width),
        AVVideoHeightKey: Int(size.height),
        AVVideoColorPropertiesKey: VideoColorInfo.sdrRec709.avVideoColorProperties,
      ]
    )
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String:
          Int(kCVPixelFormatType_32BGRA),
        kCVPixelBufferWidthKey as String: Int(size.width),
        kCVPixelBufferHeightKey as String: Int(size.height),
        kCVPixelBufferIOSurfacePropertiesKey as String:
          [:] as [String: String],
      ]
    )

    guard writer.canAdd(input) else {
      throw FixtureError.cannotAddWriterInput
    }
    writer.add(input)
    guard writer.startWriting() else {
      throw writer.error ?? FixtureError.cannotStartWriting
    }
    writer.startSession(atSourceTime: .zero)

    for frameIndex in 0..<frameCount {
      while input.isReadyForMoreMediaData == false {
        try await Task.sleep(for: .milliseconds(1))
      }
      let pixelBuffer = try makePixelBuffer(size: size)
      let presentationTime = CMTimeMultiply(
        frameDuration,
        multiplier: Int32(frameIndex)
      )
      guard adaptor.append(pixelBuffer, withPresentationTime: presentationTime) else {
        throw writer.error ?? FixtureError.cannotAppendFrame
      }
    }

    input.markAsFinished()
    await writer.finishWriting()
    guard writer.status == .completed else {
      throw writer.error ?? FixtureError.cannotFinishWriting
    }
    return outputURL
  }

  private static func makePixelBuffer(size: CGSize) throws -> CVPixelBuffer {
    var pixelBuffer: CVPixelBuffer?
    let status = CVPixelBufferCreate(
      kCFAllocatorDefault,
      Int(size.width),
      Int(size.height),
      kCVPixelFormatType_32BGRA,
      [
        kCVPixelBufferIOSurfacePropertiesKey as String:
          [:] as [String: String]
      ] as CFDictionary,
      &pixelBuffer
    )
    guard status == kCVReturnSuccess, let pixelBuffer else {
      throw FixtureError.cannotCreatePixelBuffer(status)
    }

    CVPixelBufferLockBaseAddress(pixelBuffer, [])
    defer {
      CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
    }
    guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
      throw FixtureError.missingPixelBufferStorage
    }
    let height = CVPixelBufferGetHeight(pixelBuffer)
    let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
    memset(baseAddress, 128, bytesPerRow * height)
    for y in 0..<height {
      let row =
        baseAddress
        .advanced(by: y * bytesPerRow)
        .assumingMemoryBound(to: UInt8.self)
      for alphaOffset in stride(from: 3, to: bytesPerRow, by: 4) {
        row[alphaOffset] = 255
      }
    }
    return pixelBuffer
  }
}

/// A two-node cube that authors an exact Rec.709 midtone independently of its
/// input, isolating the final delivery materialization from source conversion.
private enum ConstantRec709ColorCubeFixture {

  static let document = EditingDocument(
    mainTree: MainTree(
      features: [
        .effect(
          ColorCubeFeature(
            id: FeatureID(rawValue: "delivery-integration.constant-midtone"),
            name: "Constant Midtone",
            identifier: "delivery-integration.constant-midtone-2",
            dimension: 2,
            cubeData: makeCubeData()
          )
        )
      ]
    )
  )

  private static func makeCubeData() -> Data {
    var values = [Float](repeating: 0.5, count: 2 * 2 * 2 * 4)
    for alphaIndex in stride(from: 3, to: values.count, by: 4) {
      values[alphaIndex] = 1
    }
    return values.withUnsafeBufferPointer(Data.init)
  }
}

/// A final Unmanaged Look whose constant value exposes hidden output matching.
private enum UnmanagedConstantColorGradeFixture {

  static let lut = LUT(
    id: "delivery-integration.unmanaged-lut",
    name: "Unmanaged Delivery",
    format: .cube,
    dimension: 2,
    storedFileName: "unmanaged-delivery.cube",
    contentDigest: "unmanaged-delivery",
    colorSpaceContract: nil
  )

  static let plan = try! ColorGradePipelinePlan(
    inputConversionMode: .daVinciWideGamutIntermediate,
    baseLUT: nil,
    lookLUT: lut
  )

  static let document = EditingDocument(
    mainTree: MainTree(
      features: [
        .effect(
          ColorGradePipelineFeature(
            plan: plan,
            baseLUT: nil,
            lookLUT: ColorCubeFeature(
              id: FeatureID(rawValue: lut.id),
              name: lut.name,
              identifier: lut.id,
              dimension: 2,
              cubeData: makeCubeData()
            )
          )
        )
      ]
    )
  )

  private static func makeCubeData() -> Data {
    var values = [Float](repeating: 0.25, count: 2 * 2 * 2 * 4)
    for alphaIndex in stride(from: 3, to: values.count, by: 4) {
      values[alphaIndex] = 1
    }
    return values.withUnsafeBufferPointer(Data.init)
  }
}

/// Samples luma before AVAssetWriter encoding.
private enum EncoderFacingLuma {

  static func read(
    from prepared: PreparedFargVideoRender
  ) async throws -> Double {
    let tracks = try await prepared.asset.loadTracks(withMediaType: .video)
    guard tracks.isEmpty == false else {
      throw FixtureError.missingVideoTrack
    }
    let reader = try AVAssetReader(asset: prepared.asset)
    let output = AVAssetReaderVideoCompositionOutput(
      videoTracks: tracks,
      videoSettings: [
        kCVPixelBufferPixelFormatTypeKey as String:
          Int(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
        AVVideoColorPropertiesKey:
          prepared.outputColorInfo.avVideoColorProperties,
      ]
    )
    output.videoComposition = prepared.videoComposition
    guard reader.canAdd(output) else {
      throw FixtureError.cannotAddReaderOutput
    }
    reader.add(output)
    guard reader.startReading() else {
      throw reader.error ?? FixtureError.cannotStartReading
    }
    defer {
      if reader.status == .reading {
        reader.cancelReading()
      }
    }

    guard
      let sampleBuffer = output.copyNextSampleBuffer(),
      let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
    else {
      throw reader.error ?? FixtureError.missingDecodedPixelBuffer
    }
    return Double(try pixelBuffer.centerLuma())
  }
}

private enum FixtureError: Error {
  case cannotAddWriterInput
  case cannotStartWriting
  case cannotAppendFrame
  case cannotFinishWriting
  case cannotCreatePixelBuffer(CVReturn)
  case missingPixelBufferStorage
  case missingVideoTrack
  case cannotAddReaderOutput
  case cannotStartReading
  case missingDecodedPixelBuffer
  case unexpectedPixelFormat(OSType)
  case previewFailedWithoutError
  case previewDidNotRenderFrame
  case previewDidNotRemainFailed
  case previewEnteredUnknownState
  case previewModelFailed(String)
  case previewTimedOut
}

extension CVPixelBuffer {

  fileprivate func centerLuma() throws -> UInt8 {
    guard
      CVPixelBufferGetPixelFormatType(self)
        == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
    else {
      throw FixtureError.unexpectedPixelFormat(
        CVPixelBufferGetPixelFormatType(self)
      )
    }
    let width = CVPixelBufferGetWidth(self)
    let height = CVPixelBufferGetHeight(self)
    CVPixelBufferLockBaseAddress(self, .readOnly)
    defer {
      CVPixelBufferUnlockBaseAddress(self, .readOnly)
    }
    guard let baseAddress = CVPixelBufferGetBaseAddressOfPlane(self, 0) else {
      throw FixtureError.missingPixelBufferStorage
    }
    let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(self, 0)
    let row =
      baseAddress
      .advanced(by: height / 2 * bytesPerRow)
      .assumingMemoryBound(to: UInt8.self)
    return row[width / 2]
  }
}
