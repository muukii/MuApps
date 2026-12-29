// Compares the ported calculation with what the app calculates.
// Run with `node --test` in the `Web` directory.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

import { lightSize } from "../src/light/frame.js";
import { SkyClock, SpringFollower } from "../src/sky/clock.js";
import { skyComposition } from "../src/sky/composition.js";
import { skyEphemeris } from "../src/sky/ephemeris.js";
import { SkyPath } from "../src/sky/path.js";
import { skyPattern } from "../src/sky/pattern.js";
import { estimatedPlace } from "../src/sky/place.js";

const reference = JSON.parse(
  readFileSync(new URL("reference/reference.json", import.meta.url), "utf8"),
);

function assertClose(actual, expected, tolerance) {
  assert.equal(actual.length, expected.length);
  actual.forEach((value, index) => {
    assert.ok(
      Math.abs(value - expected[index]) <= tolerance,
      `${index}: ${value} is not ${expected[index]}`,
    );
  });
}

for (const expected of reference.skies) {
  test(`the sky matches the app: ${expected.name}`, () => {
    process.env.TZ = expected.zone;
    const sky = skyEphemeris(expected.time, expected.place);
    assertClose([sky.sun.altitude, sky.sun.azimuth], expected.sun, 1e-6);
    assertClose([sky.moon.altitude, sky.moon.azimuth], expected.moon, 1e-6);
    const moon = sky.moonAppearance;
    assertClose(
      [moon.illuminatedFraction, moon.phaseAngle, moon.brightLimbAngle],
      expected.moonAppearance, 1e-6,
    );

    // The app keeps these in 32 bits.
    const light = skyComposition(sky, expected.place, { width: 400, height: 860 });
    assertClose([...light.sunDirection, light.sunFill, light.sunHeight], expected.sunLight, 1e-6);
    assertClose([...light.moonDirection, light.moonFill, light.moonFullness], expected.moonLight, 1e-6);
    assertClose([light.moonPresence, light.borderSpread],
      [expected.moonPresence, expected.borderSpread], 1e-6);
    assertClose(light.palette.flat(), expected.palette.flat(), 1e-9);

    const pattern = skyPattern(expected.time);
    assert.equal(pattern.day, expected.pattern.day);
    assertClose([pattern.strength, ...pattern.bends],
      [expected.pattern.strength, ...expected.pattern.bends], 1e-6);
  });
}

test("the way of the light along the ruler matches the app", () => {
  const path = new SkyPath(reference.path.present, reference.path.place);
  for (const [shift, distance] of reference.path.steps) {
    assertClose([path.distanceAt(shift * 1_000)], [distance], 1e-6);
    assertClose([path.shiftAt(distance) / 1_000], [shift], 1);
  }
});

test("the light follows the ruler on the app's spring", () => {
  const follower = new SpringFollower(1);
  follower.follow(3, 0);
  for (const [seconds, value] of reference.spring) {
    assertClose([follower.valueAt(seconds * 1_000)], [value], 1e-6);
  }
});

test("a new target takes over the speed of the moment", () => {
  const follower = new SpringFollower(1);
  follower.follow(3, 0);
  const speedBefore = (follower.valueAt(100) - follower.valueAt(99.9)) / 0.1;
  follower.follow(-2, 100);
  const speedAfter = (follower.valueAt(100.1) - follower.valueAt(100)) / 0.1;
  assertClose([speedAfter], [speedBefore], 1e-4);
});

test("the light arrives at the time of the sky", (context) => {
  context.mock.timers.enable({ apis: ["Date"], now: reference.path.present });
  const clock = new SkyClock(reference.path.place);
  const light = () => clock.lightTimeAt(Date.now()) - Date.now();
  assert.equal(light(), 0);

  const shift = 5 * 3_600_000;
  clock.shift = shift;
  assert.ok(Math.abs(light()) < 1);
  context.mock.timers.tick(400);
  assert.ok(light() > 0 && light() < shift);
  context.mock.timers.tick(10_000);
  assert.ok(Math.abs(light() - shift) < 1_000);
});

test("a time zone stands in for the place, in summer as in winter", () => {
  for (const [zone, longitude] of [["Asia/Tokyo", 135], ["Europe/Berlin", 15], ["America/New_York", -75]]) {
    process.env.TZ = zone;
    for (const month of [0, 6]) {
      assert.deepEqual(estimatedPlace(new Date(2026, month, 10)), { latitude: 35, longitude });
    }
  }
});

test("the capsule stands on a phone and lies on a wide window", () => {
  const insets = { top: 0, right: 0, bottom: 0, left: 0 };
  const phone = lightSize("capsule", { width: 400, height: 860, insets: { ...insets, top: 60 } });
  assert.deepEqual(phone, { width: 368, height: 740 });
  const desktop = lightSize("capsule", { width: 1_440, height: 860, insets });
  assert.deepEqual(desktop, { width: 1_408, height: 828 });
  const tablet = lightSize("capsule", { width: 1_000, height: 800, insets });
  assert.ok(tablet.width < tablet.height);
});
