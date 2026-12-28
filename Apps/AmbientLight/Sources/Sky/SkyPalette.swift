import Foundation
import simd

/// The five colors of the sky at one moment, from the far shadow to the source
/// of the light, in Oklab.
///
/// Hand-picked palettes stand at fixed altitudes of the sun, and of the moon at
/// night. The colors in between are mixed in Oklab, so they never turn gray.
nonisolated struct SkyPalette: Equatable, Sendable {

  /// Oklab lightness, a and b, from the darkest stop to the brightest.
  let stops: [SIMD3<Double>]

  /// - Parameter moonPresence: How far moonlight has replaced the sun's
  ///   colors, from 0 to 1.
  init(sky: SkyEphemeris, moonPresence: Double) {
    let sunAltitude = sky.sun.altitude

    // Mornings are cooler than evenings. East and west differ by the sine of
    // the azimuth, and the two sets meet around noon and midnight.
    let morning = smoothstep(-0.35, 0.35, sin(sky.sun.azimuth * .pi / 180))
    let sunColors = Self.mix(
      Self.colors(in: Self.evenings, at: sunAltitude),
      Self.colors(in: Self.mornings, at: sunAltitude),
      morning
    )

    // A thinner moon darkens everything but its own light.
    var moonColors = Self.colors(in: Self.moonlights, at: sky.moon.altitude)
    for index in moonColors.indices.dropLast() {
      moonColors[index].x *= 0.72 + 0.28 * sky.moonAppearance.illuminatedFraction
    }

    let colors = Self.mix(sunColors, moonColors, moonPresence)

    // At night the light itself comes down: the bright colors most and the
    // shadows least, so the night keeps its blue. The cube root is there
    // because Oklab lightness is one.
    let dimming = (1 - cbrt(Self.nightBrightness)) * (1 - Self.daylight(sunAltitude: sunAltitude))

    // A pale light turned down is only gray, so moonlight takes on the hue of
    // its own middle tone as it dims.
    stops = colors.indices.map { index in
      let remaining = 1 - dimming * Self.dimmingWeights[index]
      let hueGain = dimming * Self.moonHueWeights[index] * moonPresence
      let color = colors[index]
      return SIMD3(
        color.x * remaining,
        color.y * remaining + colors[2].y * hueGain,
        color.z * remaining + colors[2].z * hueGain
      )
    }
  }

  /// How far the sky is from night, from 0 to 1.
  static func daylight(sunAltitude: Double) -> Double {
    smoothstep(-12, -3, sunAltitude)
  }

  /// The share of its linear light that the brightest color keeps at night.
  private static let nightBrightness = 0.30
  private static let dimmingWeights = [0.35, 0.5, 0.8, 1, 1]
  private static let moonHueWeights = [0, 0, 0, 1.3, 2.1]
}

// MARK: - Key Colors

nonisolated extension SkyPalette {

  /// The palette when a body stands at `altitude`, in degrees.
  private struct Key {
    let altitude: Double
    let colors: [SIMD3<Double>]

    init(_ altitude: Double, _ hexColors: UInt32...) {
      self.altitude = altitude
      colors = hexColors.map(SkyPalette.oklab(sRGB:))
    }
  }

  private static let nightfall = Key(-18, 0x050818, 0x0a1030, 0x101a4c, 0x16266a, 0x203a90)
  private static let days = [
    Key(22, 0x7a5a68, 0xcf9c8c, 0xf3bf98, 0xfcdcb0, 0xfff4dc),
    Key(50, 0x5a80a4, 0x93bcd8, 0xc6dce2, 0xf2f0e0, 0xfffcf2),
  ]
  private static let evenings = [nightfall] + [
    Key(-9, 0x0c1038, 0x1c1a66, 0x2c2a9c, 0x4b3cc0, 0x7a5ad0),
    Key(-4, 0x1e1048, 0x4a1c74, 0x8a2c84, 0xd04a7c, 0xf58a78),
    Key(0.5, 0x3c0c34, 0x861a3c, 0xcf3226, 0xf4621c, 0xffa048),
    Key(7, 0x561a2e, 0xa83a30, 0xe8692c, 0xfb9c3e, 0xffd088),
  ] + days
  private static let mornings = [nightfall] + [
    Key(-9, 0x08183c, 0x0e2c66, 0x1a4a90, 0x3a74b0, 0x78a4cc),
    Key(-4, 0x141c50, 0x30388c, 0x7058b0, 0xc080b8, 0xf4b0b4),
    Key(0.5, 0x301c50, 0x6c3474, 0xc05484, 0xf08478, 0xffbc90),
    Key(7, 0x4a3054, 0x9c5874, 0xe48c80, 0xfcb88c, 0xffe0b0),
  ] + days
  private static let moonlights = [
    Key(2, 0x140a14, 0x30182a, 0x5c3030, 0xc0743c, 0xffcf96),
    Key(10, 0x0b0b1e, 0x1e1c40, 0x3c3564, 0xb4949c, 0xfdeacb),
    Key(24, 0x070c1e, 0x101d42, 0x21396c, 0x7f9cc8, 0xeef4ff),
  ]

  private static func colors(in keys: [Key], at altitude: Double) -> [SIMD3<Double>] {
    guard let upper = keys.firstIndex(where: { altitude <= $0.altitude }) else {
      return keys[keys.count - 1].colors
    }
    guard upper > 0 else { return keys[0].colors }
    let below = keys[upper - 1]
    let above = keys[upper]
    return mix(
      below.colors,
      above.colors,
      smoothstep(below.altitude, above.altitude, altitude)
    )
  }

  private static func mix(
    _ a: [SIMD3<Double>], _ b: [SIMD3<Double>], _ amount: Double
  ) -> [SIMD3<Double>] {
    zip(a, b).map { $0 + ($1 - $0) * amount }
  }

  private static func oklab(sRGB hex: UInt32) -> SIMD3<Double> {
    func linear(_ shift: UInt32) -> Double {
      let value = Double((hex >> shift) & 0xff) / 255
      return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    let r = linear(16)
    let g = linear(8)
    let b = linear(0)
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    return SIMD3(
      0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
      1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
      0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    )
  }
}

nonisolated func smoothstep(_ lower: Double, _ upper: Double, _ value: Double) -> Double {
  let t = min(max((value - lower) / (upper - lower), 0), 1)
  return t * t * (3 - 2 * t)
}
