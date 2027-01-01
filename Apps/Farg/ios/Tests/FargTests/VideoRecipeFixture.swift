import FargMotionBlur
@testable import Farg
@testable import FargMedia

extension FargVideoRenderRecipe {
  /// Builds isolated compositor fixtures without a filesystem-backed LUT library.
  init(
    feature: FargFrameFeature,
    motionBlur: MotionBlurSettings,
    stabilization: FargVideoStabilizationRecipe? = nil,
    outputColorSpace: FargVideoOutputColorSpace? = nil,
    lutInputColorSpace: ColorSpaceDescriptor? = nil,
    colorGradePipeline: ColorGradePipelinePlan = .inactive
  ) {
    self.init(
      frame: FargFrameRenderRecipe(
        feature: feature,
        outputColorSpace: outputColorSpace,
        lutInputColorSpace: lutInputColorSpace,
        colorGradePipeline: colorGradePipeline
      ),
      motionBlur: motionBlur,
      stabilization: stabilization
    )
  }
}
