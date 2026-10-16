import SwiftUI

/// The HDR exposure of an emitted light, passed to its shader as a tagged color.
///
/// SwiftUI raises the display's EDR headroom only for content whose color is
/// tagged with a headroom above 1. Values a shader computes on its own carry no
/// tag, so the layer stays in standard dynamic range and clips them at SDR
/// white. Passing the exposure as a headroom-tagged color argument lets
/// SwiftUI render the scene with EDR.
///
/// The tag requests a fixed boost over SDR white instead of the display's full
/// potential headroom. The display lowers SDR white as the screen brightness
/// falls and offers more headroom in return, so requesting all of it would
/// keep the light near the panel's peak at almost every brightness. A fixed
/// request keeps the light proportional to the screen brightness, and reaches
/// the panel's peak at the top of the range.
enum LightExposure {

  /// Boost over SDR white that a light requests from the display.
  static let requestedHeadroom: Float = 4

  /// The full-scale exposure a light may use right now.
  ///
  /// - Parameter availableHeadroom: The display's current EDR headroom. The
  ///   exposure never exceeds it, so a shader can scale its brightest
  ///   channel to this value without clipping.
  static func exposure(availableHeadroom: Float) -> Float {
    min(max(availableHeadroom, 1), requestedHeadroom)
  }

  /// A linear gray whose value is `exposure(availableHeadroom:)`.
  static func color(availableHeadroom: Float) -> Color {
    let exposure = exposure(availableHeadroom: availableHeadroom)
    let gray = Color.Resolved(
      colorSpace: .sRGBLinear,
      red: exposure,
      green: exposure,
      blue: exposure
    )
    return tagged(gray)
  }

  /// Tags a color so SwiftUI renders the shader that receives it in EDR.
  static func tagged(_ color: Color.Resolved) -> Color {
    Color(Color.ResolvedHDR(color, headroom: requestedHeadroom))
  }
}
