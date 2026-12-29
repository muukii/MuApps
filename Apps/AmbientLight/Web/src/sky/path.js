// How much the look of the light changes along the times the ruler reaches. A port
// of `SkyPath.swift`.

import { skyComposition } from "./composition.js";
import { skyEphemeris } from "./ephemeris.js";
import { clamp, mix } from "./math.js";

const hour = 3_600_000;
const step = hour / 6;

/** The farthest the sky moves from the present, either way, in milliseconds. */
export const reach = 24 * hour;

/**
 * The sky changes little for hours and then all at once around sunrise and sunset.
 * Moving along this path instead of along the clock gives every change of the
 * light its share of the way.
 */
export class SkyPath {

  /** The change of the look from the earliest time to each step. */
  #distances = [0];

  constructor(present, place) {
    let previous;
    for (let shift = -reach; shift <= reach; shift += step) {
      const look = lookAt(present + shift, place);
      if (previous) {
        const change = look.reduce(
          (sum, color, index) => sum + Math.hypot(...color.map((value, part) => value - previous[index][part])),
          0,
        );
        // Even an unchanging night takes some of the way, so each distance stands
        // for one time only.
        this.#distances.push(this.#distances.at(-1) + change / look.length + 0.001);
      }
      previous = look;
    }
  }

  distanceAt(shift) {
    const position = (shift + reach) / step;
    const index = clamp(Math.trunc(position), 0, this.#distances.length - 2);
    return mix(this.#distances[index], this.#distances[index + 1], position - index);
  }

  shiftAt(distance) {
    const upper = this.#distances.findIndex((value) => value > distance);
    const index = Math.max((upper < 0 ? this.#distances.length - 1 : upper) - 1, 0);
    const [below, above] = [this.#distances[index], this.#distances[index + 1]];
    return (index + (distance - below) / (above - below)) * step - reach;
  }
}

/** The colors at five points of a coarse picture of the light, in Oklab. */
function lookAt(time, place) {
  const light = skyComposition(skyEphemeris(time, place), place, { width: 1, height: 2 });
  const across = mix(light.sunDirection[0], light.moonDirection[0], light.moonPresence);
  const up = mix(light.sunDirection[1], light.moonDirection[1], light.moonPresence);
  const fill = mix(light.sunFill, light.moonFill, light.moonPresence);
  const stops = light.palette;

  return [[0, 0], [0, 1], [0, -1], [0.6, 0], [-0.6, 0]].map(([x, y]) => {
    const level = (x * across + y * up + 2 * fill - 1) * 1.5 + 0.5;
    const position = clamp(level, 0, 1) * (stops.length - 1);
    const index = Math.min(Math.trunc(position), stops.length - 2);
    return stops[index].map((value, part) => mix(value, stops[index + 1][part], position - index));
  });
}
