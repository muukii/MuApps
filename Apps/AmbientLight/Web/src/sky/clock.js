// The time the sky shows: the present, or as far from it as the person moved it. A
// port of `SkyClock.swift`. Times are in milliseconds.

import { clamp } from "./math.js";
import { SkyPath } from "./path.js";

const minute = 60_000;

export class SkyClock {

  /** Where the changes of the light are measured for the next move. */
  place;

  #shift = 0;
  #start = Date.now();

  // The way the light takes, and how far along it the light has come, trailing
  // softly behind the hand. Neither exists before the first move.
  #path;
  #lightDistance;
  #lastMove = -Infinity;

  constructor(place) {
    this.place = place;
  }

  /** How far the sky is from the present. Later is positive. */
  get shift() {
    return this.#shift;
  }

  set shift(shift) {
    if (shift === this.#shift) return;
    const now = Date.now();
    // The path is only replaced once the light has long come to rest, since
    // distances on two paths do not compare.
    if (!this.#path || now - this.#lastMove >= 5_000) {
      this.#path = new SkyPath(now, this.place);
      this.#lightDistance = new SpringFollower(this.#path.distanceAt(this.#shift));
    }
    this.#shift = shift;
    this.#lastMove = now;
    this.#lightDistance.follow(this.#path.distanceAt(shift), now);
  }

  /** Whether the sky shows another minute than the present. */
  get isShifted() {
    return Math.abs(this.#shift) >= minute;
  }

  /** Whether the light may still be on its way to the time of the sky. */
  get isMoving() {
    return Date.now() - this.#lastMove < 5_000;
  }

  skyTimeAt(now) {
    return now + this.#shift;
  }

  /** The time the light shows, on its way to `skyTimeAt(now)`. */
  lightTimeAt(now) {
    return now + (this.#path?.shiftAt(this.#lightDistance.valueAt(now)) ?? 0);
  }

  /**
   * Seconds since the light appeared, for motion that has no real-world phase.
   *
   * The shader receives this as a 32-bit float, whose steps grow with its value.
   * So the motion runs forward for four hours and then back again, which slow
   * noise hides.
   */
  motionTimeAt(now) {
    const turn = 4 * 3_600;
    const phase = ((now - this.#start) / 1_000) % (2 * turn);
    return phase <= turn ? phase : 2 * turn - phase;
  }
}

/**
 * A value on a spring toward a target that may move at any time.
 *
 * Each new target takes over the position and the speed of the moment. The spring
 * is SwiftUI's `Spring(duration: 0.6, bounce: -0.4)`: it sets off at once and eases
 * out slowly, without passing the target.
 *
 * For a spring without bounce, `Spring.velocity` of iOS 27.2 returns the real speed
 * plus the distance to the target. So under a moving hand the app's light follows a
 * little more closely than this one, which goes on at the real speed.
 */
export class SpringFollower {

  static #slow;
  static #fast;

  static {
    // Without a bounce the spring is the sum of two decays, at these rates per second.
    const frequency = 2 * Math.PI / 0.6;
    const damping = 1 / (1 - 0.4);
    const spread = Math.sqrt(damping * damping - 1);
    this.#slow = frequency * (damping - spread);
    this.#fast = frequency * (damping + spread);
  }

  #target;
  #startValue;
  #startVelocity = 0;
  #startTime = -Infinity;

  constructor(value) {
    this.#target = value;
    this.#startValue = value;
  }

  valueAt(time) {
    return this.#stateAt(time).value;
  }

  follow(target, time) {
    const { value, velocity } = this.#stateAt(time);
    this.#startValue = value;
    this.#startVelocity = velocity;
    this.#startTime = time;
    this.#target = target;
  }

  #stateAt(time) {
    const [slow, fast] = [SpringFollower.#slow, SpringFollower.#fast];
    // Later than a minute the spring rests. A frame can be dated just before the
    // latest target.
    const seconds = clamp((time - this.#startTime) / 1_000, 0, 60);
    const offset = this.#startValue - this.#target;
    const fastShare = -(this.#startVelocity + slow * offset) / (fast - slow);
    const slowShare = offset - fastShare;
    const slowPart = slowShare * Math.exp(-slow * seconds);
    const fastPart = fastShare * Math.exp(-fast * seconds);
    return {
      value: this.#target + slowPart + fastPart,
      velocity: -slow * slowPart - fast * fastPart,
    };
  }
}
