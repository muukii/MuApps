// Where the sun and the moon stand. A port of `SkyEphemeris.swift`, which tells
// where the series come from. Angles are in degrees.

const radians = Math.PI / 180;
const sin = (value) => Math.sin(value * radians);
const cos = (value) => Math.cos(value * radians);
const asin = (value) => Math.asin(Math.min(Math.max(value, -1), 1)) / radians;
const acos = (value) => Math.acos(Math.min(Math.max(value, -1), 1)) / radians;
const atan2 = (y, x) => Math.atan2(y, x) / radians;
const normalized = (value) => ((value % 360) + 360) % 360;

/**
 * @param {number} time Milliseconds since 1970.
 * @param {{latitude: number, longitude: number}} place North and east are positive.
 */
export function skyEphemeris(time, place) {
  const days = time / 86_400_000 + 2_440_587.5 - 2_451_545;
  const t = days / 36_525;
  const obliquity = 23.439291 - 0.0130042 * t;
  const siderealTime = 280.46061837 + 360.98564736629 * days + place.longitude;

  const sunEcliptic = sunSeries(t);
  const moonEcliptic = moonSeries(t);
  const sun = equatorial(sunEcliptic, obliquity);
  const moon = equatorial(moonEcliptic, obliquity);

  // The moon is close enough that standing on the surface, instead of at the
  // Earth's centre, lowers it by up to a degree.
  const moonDirection = direction(moon, siderealTime, place.latitude);
  moonDirection.altitude -= asin(1 / moonEcliptic.distance) * cos(moonDirection.altitude);

  return {
    sun: direction(sun, siderealTime, place.latitude),
    moon: moonDirection,
    moonAppearance: appearance(
      moon, moonEcliptic.distance, sun, sunEcliptic.distance,
      siderealTime - moon.rightAscension, place.latitude,
    ),
  };
}

function sunSeries(t) {
  const anomaly = 357.52911 + 35_999.05029 * t;
  const center = (1.914602 - 0.004817 * t) * sin(anomaly)
    + 0.019993 * sin(2 * anomaly)
    + 0.000289 * sin(3 * anomaly);
  const node = 125.04 - 1_934.136 * t;
  const earthRadiiPerAstronomicalUnit = 23_455;
  return {
    longitude: 280.46646 + 36_000.76983 * t + center - 0.00569 - 0.00478 * sin(node),
    latitude: 0,
    distance: (1.00014 - 0.01671 * cos(anomaly) - 0.00014 * cos(2 * anomaly))
      * earthRadiiPerAstronomicalUnit,
  };
}

function moonSeries(t) {
  const anomaly = 135.0 + 477_198.87 * t;
  const evection = 259.3 - 413_335.36 * t;
  const variation = 235.7 + 890_534.22 * t;
  const secondAnomaly = 269.9 + 954_397.74 * t;
  const parallax = 0.9508
    + 0.0518 * cos(anomaly)
    + 0.0095 * cos(evection)
    + 0.0078 * cos(variation)
    + 0.0028 * cos(secondAnomaly);
  return {
    longitude: 218.32 + 481_267.881 * t
      + 6.29 * sin(anomaly)
      - 1.27 * sin(evection)
      + 0.66 * sin(variation)
      + 0.21 * sin(secondAnomaly)
      - 0.19 * sin(357.5 + 35_999.05 * t)
      - 0.11 * sin(186.5 + 966_404.03 * t),
    latitude: 5.13 * sin(93.3 + 483_202.02 * t)
      + 0.28 * sin(228.2 + 960_400.89 * t)
      - 0.28 * sin(318.3 + 6_003.15 * t)
      - 0.17 * sin(217.6 - 407_332.21 * t),
    distance: 1 / sin(parallax),
  };
}

function equatorial(ecliptic, obliquity) {
  return {
    rightAscension: atan2(
      sin(ecliptic.longitude) * cos(obliquity)
        - Math.tan(ecliptic.latitude * radians) * sin(obliquity),
      cos(ecliptic.longitude),
    ),
    declination: asin(
      sin(ecliptic.latitude) * cos(obliquity)
        + cos(ecliptic.latitude) * sin(obliquity) * sin(ecliptic.longitude),
    ),
  };
}

function direction({ rightAscension, declination }, siderealTime, latitude) {
  const hourAngle = siderealTime - rightAscension;
  return {
    altitude: asin(
      sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(hourAngle),
    ),
    azimuth: normalized(atan2(
      -cos(declination) * sin(hourAngle),
      sin(declination) * cos(latitude) - cos(declination) * sin(latitude) * cos(hourAngle),
    )),
  };
}

/** Combines the bodies' positions into the disc an observer sees. */
function appearance(moon, moonDistance, sun, sunDistance, hourAngle, latitude) {
  const separation = sun.rightAscension - moon.rightAscension;
  const elongation = acos(
    sin(sun.declination) * sin(moon.declination)
      + cos(sun.declination) * cos(moon.declination) * cos(separation),
  );
  const phaseAngle = atan2(
    sunDistance * sin(elongation),
    moonDistance - sunDistance * cos(elongation),
  );
  // Counterclockwise from celestial north.
  const brightLimb = atan2(
    cos(sun.declination) * sin(separation),
    sin(sun.declination) * cos(moon.declination)
      - cos(sun.declination) * sin(moon.declination) * cos(separation),
  );
  // How far celestial north leans from straight up at the moon's position.
  const parallacticAngle = atan2(
    sin(hourAngle) * cos(latitude),
    sin(latitude) * cos(moon.declination)
      - cos(latitude) * sin(moon.declination) * cos(hourAngle),
  );
  return {
    illuminatedFraction: (1 + cos(phaseAngle)) / 2,
    phaseAngle,
    brightLimbAngle: normalized(brightLimb - parallacticAngle),
  };
}
