/** One sentence on what stands in the sky, in the words of `SkyMoment.swift`. */
export function skySummary(sky) {
  const { altitude } = sky.sun;
  if (altitude >= -0.833) {
    return `The sun is ${degrees(altitude)} above the horizon`;
  }
  if (altitude >= -6) {
    return `The sun is ${degrees(-altitude)} below the horizon`;
  }
  if (sky.moon.altitude > -0.833) {
    return `The moon is ${Math.round(sky.moonAppearance.illuminatedFraction * 100)}% lit`;
  }
  return "The moon is below the horizon";
}

const degrees = (value) => `${Math.round(Math.max(value, 0))}°`;
