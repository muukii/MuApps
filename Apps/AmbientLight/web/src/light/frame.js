/**
 * The size of the light, centered on a display of `display.width` by
 * `display.height`. A port of `SkyLightFrame.swift`.
 *
 * The capsule stands, except on a display wide enough for it to lie down. It keeps
 * clear of the safe area by the same distance on opposite sides, so it stays
 * centered next to a camera cutout.
 *
 * @param {"fullScreen" | "capsule"} frame
 */
export function lightSize(frame, display) {
  switch (frame) {
    case "fullScreen":
      return { width: display.width, height: display.height };
    case "capsule": {
      const { insets } = display;
      const margin = 16;
      const width = display.width - 2 * Math.max(insets.left, insets.right, margin);
      const height = display.height - 2 * Math.max(insets.top, insets.bottom, margin);
      const lies = width >= height * 1.5;
      return { width: lies ? width : Math.min(width, height * 0.66), height };
    }
  }
}
