import CoreGraphics
import simd

/// Translates the real sky into light without a body.
///
/// Neither the sun nor the moon is drawn. Each only decides where the light
/// comes from, how much of the display it fills and which colors it has.
nonisolated struct SkyComposition: Equatable, Sendable {

  /// The moment of the motion the light starts from, and rests at when motion
  /// is reduced.
  static let initialMotionTime: Double = 20

  /// Unit vector toward the sunlight: right, up.
  let sunDirection: SIMD2<Float>
  /// How far the sun has filled the display, from 0.34 at night to 0.70.
  let sunFill: Float
  /// The sun's climb toward the zenith, from 0 to 1.
  let sunHeight: Float
  /// How far the border opens so that the layered colors of an evening have room,
  /// from 0 to 1.
  let borderSpread: Float

  /// Unit vector toward the lit edge of the moon: right, up.
  let moonDirection: SIMD2<Float>
  /// How far the moon fills the display, which follows its lit share.
  let moonFill: Float
  /// Reaches 1 at full moon, whose light has no shadow side.
  let moonFullness: Float

  /// How far moonlight has replaced sunlight, from 0 to 1.
  let moonPresence: Float

  let palette: SkyPalette

  /// The sun as the shader takes it: direction, fill and height.
  var sun: SIMD4<Float> {
    SIMD4(lowHalf: sunDirection, highHalf: SIMD2(sunFill, sunHeight))
  }

  /// The moon as the shader takes it: direction, fill and fullness.
  var moon: SIMD4<Float> {
    SIMD4(lowHalf: moonDirection, highHalf: SIMD2(moonFill, moonFullness))
  }

  init(sky: SkyEphemeris, coordinate: GeographicCoordinate, size: CGSize) {
    let sunAltitude = sky.sun.altitude
    // A low moon shines amber, which would turn the blue of a dawn gray. So the
    // moon leaves a morning with the sun 3° lower than when it enters an evening.
    let morning = SkyPalette.morning(sunAzimuth: sky.sun.azimuth)
    let darkness = 1 - smoothstep(-9, -2, sunAltitude + 3 * morning)
    let moonPresence = smoothstep(-2, 1, sky.moon.altitude) * darkness

    do {
      let shorterSide = min(size.width, size.height)
      let width = size.width / shorterSide
      let height = size.height / shorterSide

      // North of the equator the sun crosses the southern sky from left to
      // right; south of it the observer faces north and it crosses the other
      // way. A narrow display leaves less room to the sides, so there the light
      // stays closer to vertical.
      let facing: Double = coordinate.latitude >= 0 ? -1 : 1
      let reach = min(max(0, width * 0.5 - 0.40), 0.35)
      let across = facing * sin(sky.sun.azimuth * .pi / 180) * reach

      // The height moves fastest around sunrise and sunset, and flattens toward
      // the zenith.
      let climb = max(1 - exp(-(sunAltitude + 0.833) / 9), -1)
      let rest = -0.16 * height - 0.22
      let up = rest + (0.24 * height + 0.22) * climb

      let position = simd_clamp(
        SIMD2(across / 0.35, up / 0.42),
        SIMD2(repeating: -1),
        SIMD2(repeating: 1)
      )
      sunDirection = Self.direction(position * SIMD2(1, 0.8) + SIMD2(0, 0.35))
    }
    sunFill = Float(0.34 + 0.36 * smoothstep(-8, 45, sunAltitude))
    sunHeight = Float(smoothstep(0, 60, sunAltitude))
    borderSpread = Float(
      (1 - morning) * (1 - moonPresence)
        * smoothstep(-18, -9, sunAltitude) * (1 - smoothstep(4, 13, sunAltitude))
    )

    let moon = sky.moonAppearance
    let limb = moon.brightLimbAngle * .pi / 180
    let phase = moon.phaseAngle * .pi / 180
    moonDirection = Self.direction(SIMD2(-sin(limb), cos(limb)) * sin(phase))
    moonFill = Float(min(max(moon.illuminatedFraction, 0.08), 0.94))
    moonFullness = Float(smoothstep(0.93, 0.985, moon.illuminatedFraction))

    self.moonPresence = Float(moonPresence)
    palette = SkyPalette(sky: sky, moonPresence: moonPresence)
  }

  /// Normalizes `vector`, which vanishes at an exactly full moon. The small
  /// offset gives that moment a direction too.
  private static func direction(_ vector: SIMD2<Double>) -> SIMD2<Float> {
    SIMD2<Float>(simd_normalize(vector + 1e-4))
  }
}
