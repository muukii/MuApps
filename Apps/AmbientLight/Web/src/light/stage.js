import { skyComposition } from "../sky/composition.js";
import { skyEphemeris } from "../sky/ephemeris.js";
import { skyPattern } from "../sky/pattern.js";
import { lightSize } from "./frame.js";
import { SkyLightRenderer } from "./renderer.js";

/** As long as the canvases take to fade, in milliseconds. */
const fade = 800;

/**
 * The most pixels to draw. The light is soft everywhere, so a large display shows
 * no difference when the browser enlarges it, and the graphics chip stays cool.
 */
const pixelLimit = 1_400_000;

/**
 * The light on the display. Two canvases take turns, so that one look fades into
 * the next.
 */
export class LightStage {

  #surfaces;
  #shown;

  /** @param {HTMLCanvasElement[]} canvases Two, on top of each other. */
  constructor(canvases) {
    this.#surfaces = canvases.map((canvas) => ({
      canvas, renderer: new SkyLightRenderer(canvas), look: null, hiddenAt: -Infinity,
    }));
  }

  /** @param {{form: string, frame: string}} look */
  show(look, now) {
    const next = this.#surfaces.find((surface) => surface !== this.#shown);
    if (this.#shown) {
      this.#shown.hiddenAt = now;
      this.#shown.canvas.classList.remove("shown");
    }
    next.look = look;
    next.canvas.classList.toggle("capsule", look.frame === "capsule");
    next.canvas.classList.add("shown");
    this.#shown = next;
  }

  isFading(now) {
    return this.#surfaces.some((surface) => now - surface.hiddenAt <= fade);
  }

  draw({ now, lightTime, place, display, motionTime }) {
    const sky = skyEphemeris(lightTime, place);
    // The pattern belongs to today, wherever the ruler has moved the sky.
    const pattern = skyPattern(now);

    for (const surface of this.#surfaces) {
      if (surface !== this.#shown && now - surface.hiddenAt > fade) continue;

      const size = lightSize(surface.look.frame, display);
      if (size.width <= 0 || size.height <= 0) continue;
      surface.canvas.style.width = `${size.width}px`;
      surface.canvas.style.height = `${size.height}px`;
      surface.renderer.draw({
        ...surface.look,
        size,
        scale: Math.min(devicePixelRatio, Math.sqrt(pixelLimit / (size.width * size.height))),
        composition: skyComposition(sky, place, size),
        pattern,
        motionTime,
      });
    }
  }
}
