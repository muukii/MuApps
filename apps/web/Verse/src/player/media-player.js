/**
 * An audio or video file in `host`, played by the browser. It starts paused at `startTime`.
 * The page draws the controls, so the element shows none of its own.
 *
 * `onError` is called when the file cannot be loaded, at the start or later: the address of a
 * file in iCloud is good for about an hour. `onEnded` is called when the file played to its end,
 * not when a paused file was moved there.
 */
export function mediaPlayer(host, { kind, address, startTime, onError, onEnded }) {
  let isDestroyed = false;
  const element = document.createElement(kind);
  element.preload = "metadata";
  element.playsInline = true;
  element.src = address;
  // Before the file arrived, this sets where it will start. The controls do not wait for the
  // file: a phone may load nothing of it until the reader presses Play.
  element.currentTime = startTime;
  element.addEventListener("error", () => !isDestroyed && onError());
  // A browser pauses a file that plays out, just before it says "ended". A paused file that is
  // moved to its end gets "ended" without that pause.
  let hasPlayedOut = false;
  element.addEventListener("pause", () => {
    hasPlayedOut = element.ended;
  });
  for (const type of ["play", "seeking"]) element.addEventListener(type, () => (hasPlayedOut = false));
  element.addEventListener("ended", () => {
    if (!isDestroyed && hasPlayedOut) onEnded();
    hasPlayedOut = false;
  });
  host.append(element);

  return {
    whenReady: Promise.resolve(),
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
      isDestroyed = true;
      element.pause();
      // Without this the browser keeps the connection to the file open.
      element.removeAttribute("src");
      element.load();
      host.replaceChildren();
    },
  };
}
