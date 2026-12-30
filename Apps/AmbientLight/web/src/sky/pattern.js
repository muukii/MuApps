// The pattern the light sways in, which is another one every day. A port of
// `SkyPattern.swift`.

import { smoothstep } from "./math.js";

const steps = [0.5497004779019703, 0.6710436067037893, 0.8191725133961645];

/** @param {number} time Milliseconds since 1970, read on the local calendar. */
export function skyPattern(time) {
  const date = new Date(time);
  const [year, month, dayOfMonth] = [date.getFullYear(), date.getMonth(), date.getDate()];
  const start = new Date(year, month, dayOfMonth).getTime();
  const end = new Date(year, month, dayOfMonth + 1).getTime();

  // The app counts its days from 2001.
  const day = (Date.UTC(year, month, dayOfMonth) - Date.UTC(2001, 0, 1)) / 86_400_000;
  return {
    day,
    // At midnight only the breath of the light is left, which is alike every day,
    // so one day can hand over to the next unseen.
    strength: smoothstep(0, 120_000, Math.min(time - start, end - time)),
    bends: steps.map((step) => {
      const turns = day * step;
      const side = (turns - Math.floor(turns)) * 2 - 1;
      return Math.sign(side) * (0.55 + 0.65 * Math.abs(side));
    }),
  };
}
