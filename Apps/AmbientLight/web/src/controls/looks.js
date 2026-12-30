import { lightSize } from "../light/frame.js";
import { SkyLightRenderer } from "../light/renderer.js";
import { skyComposition } from "../sky/composition.js";
import { skyEphemeris } from "../sky/ephemeris.js";
import { skyPattern } from "../sky/pattern.js";

/**
 * Chooses how the light lies and, separately, the outline that holds it.
 *
 * Each picture shows the display in small, with what a click on it leads to: its
 * own option together with the current choice on the other side.
 */
export class LookPicker {

  look;
  #renderer = new SkyLightRenderer(document.createElement("canvas"));
  #inputs = [...document.querySelectorAll("#looks input")];

  /**
   * @param {{form: string, frame: string}} look
   * @param {(look: {form: string, frame: string}) => void} onChange
   */
  constructor(look, onChange) {
    this.look = look;
    for (const input of this.#inputs) {
      input.checked = look[input.name] === input.value;
      input.addEventListener("change", () => {
        this.look = { ...this.look, [input.name]: input.value };
        onChange(this.look);
      });
    }
  }

  drawPictures({ now, skyTime, place, display }) {
    const sky = skyEphemeris(skyTime, place);
    const pattern = skyPattern(now);
    // Pictures of a wide display would not fit four in a row at the longer length.
    const longerSide = display.width > display.height ? 80 : 112;
    const reduction = longerSide / Math.max(display.width, display.height);

    for (const input of this.#inputs) {
      const look = { ...this.look, [input.name]: input.value };
      const light = lightSize(look.frame, display);
      const size = { width: light.width * reduction, height: light.height * reduction };
      if (size.width <= 0 || size.height <= 0) continue;
      this.#renderer.draw({
        ...look, size, scale: devicePixelRatio,
        composition: skyComposition(sky, place, size), pattern, motionTime: 0,
      });

      const canvas = input.parentElement.querySelector("canvas");
      const width = display.width * reduction;
      const height = display.height * reduction;
      canvas.style.width = `${width}px`;
      canvas.style.height = `${height}px`;
      canvas.width = Math.round(width * devicePixelRatio);
      canvas.height = Math.round(height * devicePixelRatio);

      const context = canvas.getContext("2d", { colorSpace: "display-p3" });
      const source = this.#renderer.canvas;
      const x = Math.round((canvas.width - source.width) / 2);
      const y = Math.round((canvas.height - source.height) / 2);
      if (look.frame === "capsule") {
        context.beginPath();
        context.roundRect(x, y, source.width, source.height, Math.min(source.width, source.height) / 2);
        context.clip();
      }
      context.drawImage(source, x, y);
    }
  }
}
