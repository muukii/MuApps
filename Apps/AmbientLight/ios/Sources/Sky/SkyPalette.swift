import Foundation
import simd

/// The five colors of the sky at one moment, from the far shadow to the source
/// of the light, in Oklab.
///
/// Hand-picked palettes stand at fixed altitudes of the sun, and of the moon at
/// night. The colors in between are mixed in Oklab, where equal steps look equal.
nonisolated struct SkyPalette: Equatable, Sendable {

  /// Oklab lightness, a and b, from the shadow to the source. The source is the
  /// brightest, except under the low sun of an evening: there the gold before it is.
  let stops: [SIMD3<Double>]

  /// - Parameter moonPresence: How far moonlight has replaced the sun's
  ///   colors, from 0 to 1.
  init(sky: SkyEphemeris, moonPresence: Double) {
    let sunAltitude = sky.sun.altitude

    let sunColors = Self.mix(
      Self.colors(in: Self.evenings, at: sunAltitude),
      Self.colors(in: Self.mornings, at: sunAltitude),
      Self.morning(sunAzimuth: sky.sun.azimuth)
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

  /// How far the sky belongs to the morning, from 0 to 1.
  ///
  /// East and west differ by the sine of the azimuth, so the evening and the
  /// morning meet around noon and midnight.
  static func morning(sunAzimuth: Double) -> Double {
    smoothstep(-0.35, 0.35, sin(sunAzimuth * .pi / 180))
  }

  /// The share of its linear light that the brightest color keeps at night.
  private static let nightBrightness = 0.26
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

  // Around noon the evenings and the mornings are mixed, so their shadows must
  // not be opposites in a high sun. A red one and a blue one would meet as gray.
  private static let nightfall = Key(-18, 0x050818, 0x0a1030, 0x101a4c, 0x16266a, 0x203a90)
  private static let day = Key(50, 0x5a80a4, 0x93bcd8, 0xc6dce2, 0xf2f0e0, 0xfffcf2)
  private static let evenings = [nightfall] + [
    Key(-9.6, 0x02092e, 0x001a57, 0x00357f, 0x1356a5, 0x3073bc),
    Key(-7.4, 0x010830, 0x002360, 0x094d9d, 0x3576be, 0x5d94ca),
    Key(-5.3, 0x050531, 0x201e6f, 0x6d43a6, 0xc8569d, 0xe04667),
    Key(-3.2, 0x00082f, 0x003a72, 0x3986c3, 0xf8a052, 0xf44216),
    Key(-0.5, 0x000e32, 0x024e8c, 0x429fd2, 0xffc166, 0xff7102),
    Key(5, 0x012151, 0x1666aa, 0x67b5e1, 0xffd07b, 0xffa755),
    Key(12, 0x164279, 0x4485c2, 0x92c5e5, 0xf9da9d, 0xffe0ae),
    Key(22, 0x4971a2, 0x82b0db, 0xc6dfef, 0xf9eac6, 0xfdf1d0),
    Key(32, 0x5f82b0, 0x9bbee4, 0xd1e1eb, 0xf7eed5, 0xfef8e7),
  ] + [day]
  private static let mornings = [nightfall] + [
    Key(-9.5, 0x061442, 0x06296c, 0x0a4c9a, 0x1e79c7, 0x549ee8),
    Key(-7, 0x0b1f52, 0x0c3f86, 0x2a6cbb, 0x5e99e0, 0x90acf3),
    Key(-3.4, 0x16285e, 0x2c5298, 0x4b99d2, 0xd2aed0, 0xf8c9be),
    Key(0.5, 0x34548e, 0x6494d2, 0xaac4f0, 0xf8bfcd, 0xffe6c4),
    Key(3.5, 0x4070a8, 0x7cb0de, 0xc0cef2, 0xfed0cc, 0xffe9ba),
    Key(10, 0x4f7eb4, 0x88bbe4, 0xc8dff3, 0xf8e4dc, 0xfff4d4),
    Key(22, 0x6c98c0, 0x9fc7e5, 0xd6e4f0, 0xf7eede, 0xfffaea),
  ] + [day]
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
