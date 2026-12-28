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
nonisolated enum LightExposure {

  /// Boost over SDR white that daylight requests from the display.
  ///
  /// 1 keeps the light in standard dynamic range, where it matches the design
  /// study. Debug builds accept `-CalmLightHDRBoost 2` to try another boost on
  /// a device.
  static let requestedHeadroom: Float = {
    #if DEBUG
    let boost = UserDefaults.standard.float(forKey: "CalmLightHDRBoost")
    if boost >= 1 { return boost }
    #endif
    return 1
  }()

  /// The factor that raises the light above SDR white right now.
  ///
  /// The boost fades out with daylight, so it never undoes the dimming that
  /// `SkyPalette` applies at night.
  ///
  /// - Parameters:
  ///   - availableHeadroom: The display's current EDR headroom, which the
  ///     exposure never exceeds.
  ///   - daylight: How far the sky is from night, from 0 to 1.
  static func exposure(availableHeadroom: Float, daylight: Double) -> Float {
    let boost = min(max(availableHeadroom, 1), requestedHeadroom)
    return 1 + (boost - 1) * Float(daylight)
  }

  /// A linear gray whose value is `exposure(availableHeadroom:daylight:)`.
  static func color(availableHeadroom: Float, daylight: Double) -> Color {
    let exposure = exposure(availableHeadroom: availableHeadroom, daylight: daylight)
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
