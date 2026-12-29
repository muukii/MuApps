/**
 * An audio or video file in `host`, played by the browser. It starts paused at `startTime`.
 * The page draws the controls, so the element shows none of its own.
 */
export function mediaPlayer(host, { kind, address, startTime }) {
  const element = document.createElement(kind);
  element.preload = "metadata";
  element.playsInline = true;
  element.src = address;

  const whenReady = new Promise((resolve, reject) => {
    element.addEventListener(
      "loadedmetadata",
      () => {
        element.currentTime = startTime;
        resolve();
      },
      { once: true },
    );
    element.addEventListener("error", () => reject(new Error("The file could not be played.")), { once: true });
  });
  host.append(element);

  return {
    whenReady,
    currentTime: () => element.currentTime,
    // A file that is still arriving has no length yet.
    duration: () => (Number.isFinite(element.duration) ? element.duration : 0),
    isPlaying: () => !element.paused && !element.ended,
    // A play that the browser refuses leaves the file paused, and the page shows that.
    play: () => void element.play().catch(() => {}),
    pause: () => element.pause(),
    seek: (seconds) => {
      element.currentTime = seconds;
    },
    setRate: (rate) => {
      element.playbackRate = rate;
    },
    destroy() {
      element.pause();
      host.replaceChildren();
    },
  };
}
