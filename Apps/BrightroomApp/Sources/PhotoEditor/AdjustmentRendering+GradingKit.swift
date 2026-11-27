import BrightroomGradingKit
import BrightroomParametric

extension AdjustmentRendering {

  /// GradingKit's calibrated calculations (`GradingImplementation`, with its
  /// default Exposure shoulder) for the adjustments it covers, and
  /// Brightroom's standard calculations for the rest: what the editor renders
  /// with unless a test passes another (`PhotoEditorModel.adjustmentRendering`).
  ///
  /// GradingKit calculates Exposure, Highlights, Shadows, Whites, Blacks,
  /// Vibrance, Saturation, Color Grading, Texture, Clarity, Dehaze and the
  /// grain, also inside a filter preset. Everything else, such as Contrast,
  /// white balance, the vignette and the presets' fade, keeps Brightroom's
  /// calculations.
  static let gradingKit: AdjustmentRendering = {
    var setup = AdjustmentRendering.Setup()
    GradingImplementation().install(into: &setup)
    return setup.makeRendering()
  }()
}
