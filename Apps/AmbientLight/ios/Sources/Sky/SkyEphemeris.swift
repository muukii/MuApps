import Foundation

/// A place on Earth, in degrees. North and east are positive.
nonisolated struct GeographicCoordinate: Equatable, Codable, Sendable {
  var latitude: Double
  var longitude: Double

  /// A place with roughly the right clock: solar noon near midday, at a
  /// middle northern latitude because a time zone does not reveal one.
  static func estimated(for timeZone: TimeZone, at date: Date = .now) -> GeographicCoordinate {
    let standardOffset = Double(timeZone.secondsFromGMT(for: date))
      - timeZone.daylightSavingTimeOffset(for: date)
    return GeographicCoordinate(latitude: 35, longitude: standardOffset / 240)
  }
}

/// Where the sun and the moon stand for an observer at one moment.
///
/// The sun follows the low-precision solution in Meeus, *Astronomical
/// Algorithms*, chapter 25. The moon follows the low-precision series of the
/// Astronomical Almanac. Both stay within a few tenths of a degree, which is
/// finer than the artwork can show.
///
/// Altitudes are geometric: they leave out atmospheric refraction, so a body's
/// upper edge meets the horizon at an altitude of about -0.83°.
nonisolated struct SkyEphemeris: Equatable, Sendable {

  /// A direction in the observer's sky, in degrees.
  struct Direction: Equatable, Sendable {
    /// Height above the horizon.
    var altitude: Double
    /// Compass bearing, clockwise from north.
    var azimuth: Double
  }

  /// How the moon's disc is lit and turned, in degrees and fractions.
  struct MoonAppearance: Equatable, Sendable {
    /// The lit share of the disc, from 0 (new) to 1 (full).
    var illuminatedFraction: Double
    /// Sun–moon–Earth angle: 0 at full moon, 180 at new moon.
    var phaseAngle: Double
    /// Direction of the lit edge, counterclockwise from straight up.
    var brightLimbAngle: Double
    /// Direction of the moon's celestial north, counterclockwise from up.
    var northAngle: Double
  }

  let sun: Direction
  let moon: Direction
  let moonAppearance: MoonAppearance

  init(date: Date, coordinate: GeographicCoordinate) {
    // Days and centuries since J2000.0. Terrestrial time runs about 69 s ahead
    // of the clock, which moves the moon by only 0.01°, so it is left out.
    let days = date.timeIntervalSince1970 / 86_400 + 2_440_587.5 - 2_451_545
    let t = days / 36_525

    let obliquity = 23.439291 - 0.0130042 * t
    let siderealTime = 280.46061837 + 360.98564736629 * days + coordinate.longitude

    let sun = Self.sun(centuries: t)
    let moon = Self.moon(centuries: t)
    let sunEquatorial = Equatorial(ecliptic: sun, obliquity: obliquity)
    let moonEquatorial = Equatorial(ecliptic: moon, obliquity: obliquity)

    self.sun = sunEquatorial.direction(siderealTime: siderealTime, latitude: coordinate.latitude)

    // The moon is close enough that standing on the surface, instead of at the
    // Earth's centre, lowers it by up to a degree.
    var moonDirection = moonEquatorial.direction(
      siderealTime: siderealTime,
      latitude: coordinate.latitude
    )
    let parallax = asinDegrees(1 / moon.distance)
    moonDirection.altitude -= parallax * cosDegrees(moonDirection.altitude)
    self.moon = moonDirection

    moonAppearance = Self.appearance(
      moon: moonEquatorial,
      moonDistance: moon.distance,
      sun: sunEquatorial,
      sunDistance: sun.distance,
      hourAngle: siderealTime - moonEquatorial.rightAscension,
      latitude: coordinate.latitude
    )
  }
}

// MARK: - Series

nonisolated extension SkyEphemeris {

  /// Ecliptic coordinates in degrees, with the distance in Earth radii.
  fileprivate struct Ecliptic {
    var longitude: Double
    var latitude: Double
    var distance: Double
  }

  fileprivate static func sun(centuries t: Double) -> Ecliptic {
    let meanLongitude = 280.46646 + 36_000.76983 * t
    let anomaly = 357.52911 + 35_999.05029 * t
    let center = (1.914602 - 0.004817 * t) * sinDegrees(anomaly)
      + 0.019993 * sinDegrees(2 * anomaly)
      + 0.000289 * sinDegrees(3 * anomaly)
    let node = 125.04 - 1_934.136 * t
    let earthRadiiPerAstronomicalUnit = 23_455.0
    return Ecliptic(
      longitude: meanLongitude + center - 0.00569 - 0.00478 * sinDegrees(node),
      latitude: 0,
      distance: (1.00014 - 0.01671 * cosDegrees(anomaly) - 0.00014 * cosDegrees(2 * anomaly))
        * earthRadiiPerAstronomicalUnit
    )
  }

  fileprivate static func moon(centuries t: Double) -> Ecliptic {
    let anomaly = 135.0 + 477_198.87 * t
    let evection = 259.3 - 413_335.36 * t
    let variation = 235.7 + 890_534.22 * t
    let secondAnomaly = 269.9 + 954_397.74 * t

    let longitude = 218.32 + 481_267.881 * t
      + 6.29 * sinDegrees(anomaly)
      - 1.27 * sinDegrees(evection)
      + 0.66 * sinDegrees(variation)
      + 0.21 * sinDegrees(secondAnomaly)
      - 0.19 * sinDegrees(357.5 + 35_999.05 * t)
      - 0.11 * sinDegrees(186.5 + 966_404.03 * t)
    let latitude = 5.13 * sinDegrees(93.3 + 483_202.02 * t)
      + 0.28 * sinDegrees(228.2 + 960_400.89 * t)
      - 0.28 * sinDegrees(318.3 + 6_003.15 * t)
      - 0.17 * sinDegrees(217.6 - 407_332.21 * t)
    let parallax = 0.9508
      + 0.0518 * cosDegrees(anomaly)
      + 0.0095 * cosDegrees(evection)
      + 0.0078 * cosDegrees(variation)
      + 0.0028 * cosDegrees(secondAnomaly)
    return Ecliptic(
      longitude: longitude,
      latitude: latitude,
      distance: 1 / sinDegrees(parallax)
    )
  }

  /// Combines the bodies' sky positions into the disc an observer sees.
  fileprivate static func appearance(
    moon: Equatorial,
    moonDistance: Double,
    sun: Equatorial,
    sunDistance: Double,
    hourAngle: Double,
    latitude: Double
  ) -> MoonAppearance {
    let separation = sun.rightAscension - moon.rightAscension
    let elongation = acosDegrees(
      sinDegrees(sun.declination) * sinDegrees(moon.declination)
        + cosDegrees(sun.declination) * cosDegrees(moon.declination) * cosDegrees(separation)
    )
    let phaseAngle = atan2Degrees(
      sunDistance * sinDegrees(elongation),
      moonDistance - sunDistance * cosDegrees(elongation)
    )
    // Counterclockwise from celestial north.
    let brightLimb = atan2Degrees(
      cosDegrees(sun.declination) * sinDegrees(separation),
      sinDegrees(sun.declination) * cosDegrees(moon.declination)
        - cosDegrees(sun.declination) * sinDegrees(moon.declination) * cosDegrees(separation)
    )
    // How far celestial north leans from straight up at the moon's position.
    let parallacticAngle = atan2Degrees(
      sinDegrees(hourAngle) * cosDegrees(latitude),
      sinDegrees(latitude) * cosDegrees(moon.declination)
        - cosDegrees(latitude) * sinDegrees(moon.declination) * cosDegrees(hourAngle)
    )
    return MoonAppearance(
      illuminatedFraction: (1 + cosDegrees(phaseAngle)) / 2,
      phaseAngle: phaseAngle,
      brightLimbAngle: normalizedDegrees(brightLimb - parallacticAngle),
      northAngle: normalizedDegrees(-parallacticAngle)
    )
  }

  fileprivate struct Equatorial {
    let rightAscension: Double
    let declination: Double

    init(ecliptic: Ecliptic, obliquity: Double) {
      rightAscension = atan2Degrees(
        sinDegrees(ecliptic.longitude) * cosDegrees(obliquity)
          - tan(ecliptic.latitude * .pi / 180) * sinDegrees(obliquity),
        cosDegrees(ecliptic.longitude)
      )
      declination = asinDegrees(
        sinDegrees(ecliptic.latitude) * cosDegrees(obliquity)
          + cosDegrees(ecliptic.latitude) * sinDegrees(obliquity) * sinDegrees(ecliptic.longitude)
      )
    }

    func direction(siderealTime: Double, latitude: Double) -> Direction {
      let hourAngle = siderealTime - rightAscension
      let altitude = asinDegrees(
        sinDegrees(latitude) * sinDegrees(declination)
          + cosDegrees(latitude) * cosDegrees(declination) * cosDegrees(hourAngle)
      )
      let azimuth = atan2Degrees(
        -cosDegrees(declination) * sinDegrees(hourAngle),
        sinDegrees(declination) * cosDegrees(latitude)
          - cosDegrees(declination) * sinDegrees(latitude) * cosDegrees(hourAngle)
      )
      return Direction(altitude: altitude, azimuth: normalizedDegrees(azimuth))
    }
  }
}

// MARK: - Degree Trigonometry

nonisolated private func sinDegrees(_ value: Double) -> Double { sin(value * .pi / 180) }
nonisolated private func cosDegrees(_ value: Double) -> Double { cos(value * .pi / 180) }
nonisolated private func asinDegrees(_ value: Double) -> Double {
  asin(min(max(value, -1), 1)) * 180 / .pi
}
nonisolated private func acosDegrees(_ value: Double) -> Double {
  acos(min(max(value, -1), 1)) * 180 / .pi
}
nonisolated private func atan2Degrees(_ y: Double, _ x: Double) -> Double {
  atan2(y, x) * 180 / .pi
}
nonisolated private func normalizedDegrees(_ value: Double) -> Double {
  let remainder = value.truncatingRemainder(dividingBy: 360)
  return remainder < 0 ? remainder + 360 : remainder
}
