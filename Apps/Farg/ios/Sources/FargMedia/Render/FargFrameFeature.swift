//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric

/// The ordered single-frame features Färg evaluates over a video frame or a
/// still.
///
/// This is Färg's root feature. Its body evaluates source interpretation, the
/// shared pre-grade adjustments, the fixed color grade, and Film Grain in that
/// order, and each member receives the previous member's output. A `nil`
/// member contributes nothing, so a stage that is off is absent rather than
/// flagged. Every member keeps its input's extent, so the root feature does
/// too.
package nonisolated struct FargFrameFeature: ImageEffect, Equatable {

  /// Decodes an explicitly selected camera Log input into the linear working
  /// space.
  var cameraLogDecode: CameraLogDecodeFeature?

  /// Relative Temperature and Tint, present while they are not neutral.
  var whiteBalance: WhiteBalanceFeature?

  /// Exposure in EV, present while it is not neutral.
  var exposure: ExposureFeature?

  /// The YRGB Tone Curve. A curve that renders as identity returns its input.
  var toneCurve: ToneCurveFeature?

  /// The eight-band Color Mixer. Neutral bands return their input.
  var colorMixer: ColorMixerFeature?

  /// The selected Input strategy and Look LUT, present while the plan is
  /// active.
  var colorGrade: ColorGradePipelineFeature?

  /// One LUT applied directly to the values it receives, without the color
  /// grade's boundary transforms.
  ///
  /// Settings uses it to inspect an Unmanaged LUT against a sample's stored
  /// pixel values; the editor's recipes leave it out.
  var directLUT: ColorCubeFeature?

  /// Post-grade film grain, present while grain is on.
  var grain: FilmGrainFeature?

  package var body: some ImageEffect {
    cameraLogDecode
    whiteBalance
    exposure
    toneCurve
    colorMixer
    colorGrade
    directLUT
    grain
  }
}
