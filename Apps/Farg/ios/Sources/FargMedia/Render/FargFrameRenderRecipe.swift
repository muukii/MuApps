//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AVFoundation
import BrightroomParametric
import CoreImage
import FargMotionBlur

/// Everything needed to interpret and grade one frame, independent of
/// capture, playback, timeline analysis, or the encoder.
package nonisolated struct FargFrameRenderRecipe: Sendable {
  package let feature: FargFrameFeature

  /// Final destination and metadata selected after the fixed grade.
  ///
  /// Pass-through recipes defer to the source. Rec.709 is selected for
  /// every analytic Video Input and every current LUT recipe. The compiled
  /// grade's delivery mode separately decides whether pixels are color-matched
  /// to this destination or an Unmanaged result is written numerically.
  package let outputColorSpace: FargVideoOutputColorSpace?

  /// Active clip-specific CST input selected before pre-Look adjustments.
  ///
  /// `nil` preserves the recorded source path or indicates that Base LUT owns
  /// input preparation. Non-`nil` values identify the exact transfer-and-gamut
  /// pairing decoded for the DaVinci Intermediate strategy.
  package let lutInputColorSpace: ColorSpaceDescriptor?

  /// The selected Input strategy and Look LUT plan evaluated after source
  /// handling and shared pre-Look adjustments.
  package let colorGradePipeline: ColorGradePipelinePlan

  /// Whether this recipe actually evaluates the analytic input transform.
  ///
  /// A verified Video Input is decoded even without a LUT, then materialized by
  /// the recipe's explicit final Rec.709 delivery contract.
  package var usesInputColorTransform: Bool { lutInputColorSpace != nil }

  /// Source wrapping policy required before the frame feature's first member
  /// runs.
  package var sourceColorManagement: MotionBlurSourceColorManagement {
    switch colorGradePipeline.inputConversionMode {
    case .baseLUT:
      // An active Base/Look path intentionally owns the source's code values.
      return colorGradePipeline.isActive ? .unmanaged : .automatic
    case .noConversion, .daVinciWideGamutIntermediate:
      return usesInputColorTransform ? .unmanaged : .automatic
    }
  }
}

extension FargFrameRenderRecipe {
  /// Resolves the source and LUT boundaries once per edit, outside the display loop.
  @MainActor
  package init(
    input: ColorSpaceDescriptor?,
    plan: ColorGradePipelinePlan,
    library: any CameraLookLibrary,
    whiteBalance: WhiteBalanceFeature? = nil,
    exposure: ExposureFeature? = nil,
    toneCurve: ToneCurveFeature.Curves = .neutral,
    colorMixer: ColorMixerFeature.Bands = .neutral,
    grain: FilmGrainFeature? = nil
  ) throws {
    let source: ColorSpaceDescriptor?
    switch plan.inputConversionMode {
    case .baseLUT:
      source = nil
    case .noConversion, .daVinciWideGamutIntermediate:
      source = input?.cameraLogSpecification == nil ? nil : input
    }

    var feature = FargFrameFeature(
      cameraLogDecode: source.map { CameraLogDecodeFeature(inputColorSpace: $0) },
      whiteBalance: whiteBalance,
      exposure: exposure,
      toneCurve: ToneCurveFeature(curves: toneCurve),
      colorMixer: ColorMixerFeature(bands: colorMixer),
      grain: grain
    )
    if plan.isActive {
      feature.colorGrade = try ColorGradePipelineFeature(
        plan: plan,
        baseLUT: plan.baseLUT.map { try library.feature(for: $0) },
        lookLUT: plan.lookLUT.map { try library.feature(for: $0) }
      )
    }
    self.init(
      feature: feature,
      outputColorSpace: source != nil || plan.isActive ? .rec709 : nil,
      lutInputColorSpace: source,
      colorGradePipeline: plan
    )
  }

  /// Preserves the encoded channel values when the graph owns Log decoding.
  package func sourceImage(from buffer: CVPixelBuffer) -> CIImage {
    switch sourceColorManagement {
    case .automatic: CIImage(cvPixelBuffer: buffer)
    case .unmanaged: CIImage(cvPixelBuffer: buffer, options: [.colorSpace: NSNull()])
    }
  }
}

/// Evaluates the frame graph and prepares its final output exactly once.
/// The caller owns geometry, presentation timing and the destination surface.
package nonisolated struct FargFrameRenderer: Sendable {
  private let renderer = VideoRenderer()
  package let outputColorSpace: CGColorSpace?
  package let deliveryMode: ColorGradePipelineDeliveryMode

  package init(
    outputColorSpace: CGColorSpace?,
    deliveryMode: ColorGradePipelineDeliveryMode
  ) {
    self.outputColorSpace = outputColorSpace
    self.deliveryMode = deliveryMode
  }

  package func render(
    _ image: CIImage,
    feature: FargFrameFeature,
    extent: CGRect,
    time: CMTime
  ) throws -> CIImage {
    let output = try renderer.makeImage(
      from: image,
      feature: feature,
      renderExtent: extent,
      presentationTime: time
    )
    guard let outputColorSpace else { return output }
    return try FargCIContext.prepareForMaterialization(
      output,
      deliveryMode: deliveryMode,
      destinationColorSpace: outputColorSpace
    )
  }
}
