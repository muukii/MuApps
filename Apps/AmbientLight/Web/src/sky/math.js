export const clamp = (value, lower, upper) => Math.min(Math.max(value, lower), upper);

export const mix = (from, to, amount) => from + (to - from) * amount;

export function smoothstep(lower, upper, value) {
  const t = clamp((value - lower) / (upper - lower), 0, 1);
  return t * t * (3 - 2 * t);
}
