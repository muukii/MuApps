// Translates the real sky into light without a body. A port of
// `SkyComposition.swift`.

import { clamp, smoothstep } from "./math.js";
import { morning, skyPalette } from "./palette.js";

/**
 * Where the light comes from, how much of the display it fills and its colors.
 *
 * Directions are unit vectors: right, up.
 *
 * @param {{width: number, height: number}} size The size of the light.
 */
export function skyComposition(sky, place, size) {
  const sunAltitude = sky.sun.altitude;
  // A low moon shines amber, which would turn the blue of a dawn gray. So the moon
  // leaves a morning with the sun 3° lower than when it enters an evening.
  const morningShare = morning(sky.sun.azimuth);
  const darkness = 1 - smoothstep(-9, -2, sunAltitude + 3 * morningShare);
  const moonPresence = smoothstep(-2, 1, sky.moon.altitude) * darkness;

  const shorterSide = Math.min(size.width, size.height);
  const width = size.width / shorterSide;
  const height = size.height / shorterSide;

  // North of the equator the sun crosses the southern sky from left to right;
  // south of it the observer faces north and it crosses the other way. A narrow
  // display leaves less room to the sides, so there the light stays closer to
  // vertical.
  const facing = place.latitude >= 0 ? -1 : 1;
  const reach = Math.min(Math.max(0, width * 0.5 - 0.40), 0.35);
  const across = facing * Math.sin(sky.sun.azimuth * Math.PI / 180) * reach;

  // The height moves fastest around sunrise and sunset, and flattens toward the
  // zenith.
  const climb = Math.max(1 - Math.exp(-(sunAltitude + 0.833) / 9), -1);
  const up = -0.16 * height - 0.22 + (0.24 * height + 0.22) * climb;

  const moon = sky.moonAppearance;
  const limb = moon.brightLimbAngle * Math.PI / 180;
  const phase = Math.sin(moon.phaseAngle * Math.PI / 180);

  return {
    sunDirection: direction(clamp(across / 0.35, -1, 1), clamp(up / 0.42, -1, 1) * 0.8 + 0.35),
    sunFill: 0.34 + 0.36 * smoothstep(-8, 45, sunAltitude),
    sunHeight: smoothstep(0, 60, sunAltitude),
    borderSpread: (1 - morningShare) * (1 - moonPresence)
      * smoothstep(-18, -9, sunAltitude) * (1 - smoothstep(4, 13, sunAltitude)),
    moonDirection: direction(-Math.sin(limb) * phase, Math.cos(limb) * phase),
    moonFill: clamp(moon.illuminatedFraction, 0.08, 0.94),
    moonFullness: smoothstep(0.93, 0.985, moon.illuminatedFraction),
    moonPresence,
    palette: skyPalette(sky, moonPresence),
  };
}

/** The small offset gives an exactly full moon, whose vector vanishes, a direction. */
function direction(x, y) {
  const length = Math.hypot(x + 1e-4, y + 1e-4);
  return [(x + 1e-4) / length, (y + 1e-4) / length];
}
