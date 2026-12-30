import { fragmentShader, vertexShader } from "./shader.js";

/** The moment of the motion the light starts from, and rests at. */
export const initialMotionTime = 20;

const uniformNames = [
  "size", "displayScale", "time", "day", "pattern", "sun", "moon", "moonPresence", "borderSpread",
  "isCapsule", "stops",
];

/** Draws one composition of the light on a canvas, with WebGL 2. */
export class SkyLightRenderer {

  #gl;
  #programs = new Map();

  constructor(canvas) {
    this.canvas = canvas;
    this.#gl = canvas.getContext("webgl2", {
      alpha: false, antialias: false, depth: false, powerPreference: "low-power",
    });
    if (!this.#gl) throw new Error("WebGL 2 is not available");

    // The palette was picked as sRGB numbers and is read as Display P3, which gives
    // every hue more depth. A browser without it shows the colors as picked.
    if ("drawingBufferColorSpace" in this.#gl) {
      this.#gl.drawingBufferColorSpace = "display-p3";
    }

    // Phones take the context away from a page in the background. Everything is
    // compiled again with the next frame after it is back.
    canvas.addEventListener("webglcontextlost", (event) => event.preventDefault());
    canvas.addEventListener("webglcontextrestored", () => this.#programs.clear());
  }

  /**
   * @param {object} light
   * @param {"edge" | "sides"} light.form
   * @param {"fullScreen" | "capsule"} light.frame
   * @param {{width: number, height: number}} light.size In CSS pixels.
   * @param {number} light.scale Canvas pixels per CSS pixel.
   * @param {number} light.motionTime Seconds since the light appeared.
   */
  draw({ form, frame, size, scale, composition, pattern, motionTime }) {
    const gl = this.#gl;
    if (gl.isContextLost()) return;

    const width = Math.max(Math.round(size.width * scale), 1);
    const height = Math.max(Math.round(size.height * scale), 1);
    if (this.canvas.width !== width || this.canvas.height !== height) {
      this.canvas.width = width;
      this.canvas.height = height;
    }
    gl.viewport(0, 0, width, height);

    const { program, uniforms } = this.#program(form);
    gl.useProgram(program);
    // The size the pixels cover, so the light stays centered after the rounding.
    gl.uniform2f(uniforms.size, width / scale, height / scale);
    gl.uniform1f(uniforms.displayScale, scale);
    gl.uniform1f(uniforms.time, initialMotionTime + motionTime);
    gl.uniform1f(uniforms.day, pattern.day);
    gl.uniform4f(uniforms.pattern, ...pattern.bends, pattern.strength);
    gl.uniform4f(uniforms.sun, ...composition.sunDirection, composition.sunFill, composition.sunHeight);
    gl.uniform4f(uniforms.moon, ...composition.moonDirection, composition.moonFill, composition.moonFullness);
    gl.uniform1f(uniforms.moonPresence, composition.moonPresence);
    gl.uniform1f(uniforms.borderSpread, composition.borderSpread);
    gl.uniform1f(uniforms.isCapsule, frame === "capsule" ? 1 : 0);
    gl.uniform3fv(uniforms.stops, composition.palette.flat());
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  }

  /** The pixels of the last `draw`, in the same task, as rows from the top. */
  readPixels() {
    const gl = this.#gl;
    const { width, height } = this.canvas;
    const pixels = new Uint8Array(width * height * 4);
    gl.readPixels(0, 0, width, height, gl.RGBA, gl.UNSIGNED_BYTE, pixels);
    const rows = [];
    for (let y = height - 1; y >= 0; y--) {
      rows.push(pixels.subarray(y * width * 4, (y + 1) * width * 4));
    }
    return rows;
  }

  #program(form) {
    const known = this.#programs.get(form);
    if (known) return known;

    const gl = this.#gl;
    const program = gl.createProgram();
    for (const [type, source] of [
      [gl.VERTEX_SHADER, vertexShader],
      [gl.FRAGMENT_SHADER, fragmentShader(form)],
    ]) {
      const shader = gl.createShader(type);
      gl.shaderSource(shader, source);
      gl.compileShader(shader);
      if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS) && !gl.isContextLost()) {
        throw new Error(gl.getShaderInfoLog(shader));
      }
      gl.attachShader(program, shader);
    }
    gl.linkProgram(program);
    const uniforms = Object.fromEntries(
      uniformNames.map((name) => [name, gl.getUniformLocation(program, name)]),
    );
    const built = { program, uniforms };
    this.#programs.set(form, built);
    return built;
  }
}
