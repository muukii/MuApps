import CoreGraphics
import simd

/// Translates the real sky into the picture on the display.
///
/// The display is a patch of black space with one light floating in it. Real
/// directions decide where that light hangs, what color it has and which body
/// it is; the sizes are artistic, since a true-scale sun would be a dot.
nonisolated struct SkyComposition: Equatable, Sendable {

  /// One luminous disc, in points with the origin at the top left.
  struct Body: Equatable, Sendable {
    var center: CGPoint
    /// Linear sRGB, with the brightest channel at 1.
    var color: SIMD3<Float>
    /// Brightness relative to the light's full exposure.
    var intensity: Float
    /// How firmly the horizon hides what is below it, from 0 to 1.
    var horizonStrength: Float
  }

  var radius: CGFloat
  var horizon: CGFloat
  var sun: Body
  var moon: Body
  /// Glow left along the horizon around sunrise and sunset, from 0 to 1.
  var afterglow: Float
  /// Faint blue pool that keeps a moonless night lit, from 0 to 1.
  var nightGlow: Float
  /// Direction of the sunlight on the moon: right, up, toward the viewer.
  var moonLight: SIMD3<Float>
  /// Counterclockwise tilt of the moon's north, in radians.
  var moonTilt: Float

  init(sky: SkyEphemeris, coordinate: GeographicCoordinate, size: CGSize) {
    let shorterSide = min(size.width, size.height)
    let radius = shorterSide * 0.22
    let horizon = size.height * 0.66

    // North of the equator the bodies cross the southern sky from left to
    // right; south of it the observer faces north and they cross the other way.
    let facing: Double = coordinate.latitude >= 0 ? -1 : 1

    func center(of direction: SkyEphemeris.Direction) -> CGPoint {
      let across = facing * sin(direction.azimuth * .pi / 180)
      // Room for the glow to fade out on both sides, even at the far ends.
      let reach = min(max(0, size.width * 0.5 - shorterSide * 0.40), shorterSide * 0.35)
      // A disc this large needs more than its true two minutes to set. The
      // curve starts from the true moment its upper edge appears, takes about
      // half an hour to clear the horizon, and flattens toward the zenith.
      let climb = 1 - exp(-(direction.altitude + Self.upperEdgeAltitude) / 9)
      let travel = size.height * 0.24 + radius
      return CGPoint(
        x: size.width * 0.5 + across * reach,
        // Far below the horizon the curve would run away; the body is dark there.
        y: horizon + radius - travel * max(climb, -1)
      )
    }

    func horizonStrength(_ altitude: Double) -> Float {
      1 - smoothstep(7, 18, altitude)
    }

    let sunAltitude = sky.sun.altitude
    let moonAltitude = sky.moon.altitude
    let darkness = 1 - smoothstep(-9, -2, sunAltitude)
    let moonPresence = smoothstep(-2, 1, moonAltitude) * darkness

    self.radius = radius
    self.horizon = horizon
    sun = Body(
      center: center(of: sky.sun),
      color: Self.sunlight(altitude: sunAltitude),
      intensity: smoothstep(-2.5, 0, sunAltitude)
        * (0.55 + 0.45 * smoothstep(0, 20, sunAltitude)),
      horizonStrength: horizonStrength(sunAltitude)
    )
    moon = Body(
      center: center(of: sky.moon),
      // Moonlight is reflected sunlight, but the night-adapted eye reads it as
      // paler and cooler. Halve the reddening, and lean blue once it is high.
      color: Self.sunlight(altitude: moonAltitude).squareRoot()
        * simd_mix(SIMD3(1, 1, 1), SIMD3(0.86, 0.95, 1.12), .init(repeating: smoothstep(4, 25, moonAltitude))),
      intensity: moonPresence * 0.7,
      horizonStrength: horizonStrength(moonAltitude)
    )
    afterglow = smoothstep(-15, -2, sunAltitude) * (1 - smoothstep(1, 12, sunAltitude))
    nightGlow = darkness * (1 - 0.85 * moonPresence)

    let phase = sky.moonAppearance.phaseAngle * .pi / 180
    let limb = sky.moonAppearance.brightLimbAngle * .pi / 180
    moonLight = SIMD3(
      Float(-sin(limb) * sin(phase)),
      Float(cos(limb) * sin(phase)),
      Float(cos(phase))
    )
    moonTilt = Float(sky.moonAppearance.northAngle * .pi / 180)
  }

  private static let upperEdgeAltitude = 0.833

  /// The color left in sunlight after crossing the atmosphere.
  ///
  /// Blue scatters out first, and at the horizon the light crosses about 38
  /// times as much air as overhead. Uses the Kasten–Young air mass with
  /// Rayleigh and a hazy aerosol optical depths at 650, 570 and 475 nm.
  static func sunlight(altitude: Double) -> SIMD3<Float> {
    let altitude = max(altitude, 0)
    let airMass = 1 / (sin(altitude * .pi / 180) + 0.50572 * pow(altitude + 6.07995, -1.6364))
    let opticalDepth = SIMD3(0.050, 0.086, 0.180) + SIMD3(0.160, 0.187, 0.237)
    let transmitted = SIMD3(
      exp(-opticalDepth.x * airMass),
      exp(-opticalDepth.y * airMass),
      exp(-opticalDepth.z * airMass)
    )
    return SIMD3<Float>(transmitted / transmitted.max())
  }
}

nonisolated private func smoothstep(_ lower: Double, _ upper: Double, _ value: Double) -> Float {
  let t = min(max((value - lower) / (upper - lower), 0), 1)
  return Float(t * t * (3 - 2 * t))
}
