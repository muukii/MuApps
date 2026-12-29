const apiAddress = "https://www.youtube.com/iframe_api";

/** YouTube's states for a video that runs: playing, and loading more of itself. */
const runningStates = [1, 3];

let api = null;

/** YouTube's player script, loaded once. It calls a function of this name when it is there. */
function loadAPI() {
  api ??= new Promise((resolve, reject) => {
    window.onYouTubeIframeAPIReady = () => resolve(window.YT);
    const script = document.createElement("script");
    script.src = apiAddress;
    script.onerror = () => {
      api = null;
      reject(new Error("YouTube could not be reached."));
    };
    document.head.append(script);
  });
  return api;
}

/**
 * A YouTube video in `host`, through YouTube's own player, as in the app. It starts paused at
 * `startTime`. `onError` gets YouTube's number for what went wrong: 101 and 150 mean that the
 * owner does not allow the video on other sites.
 */
export function youTubePlayer(host, { videoID, startTime, onError }) {
  let player = null;
  let isDestroyed = false;

  const whenReady = loadAPI().then(
    (YT) =>
      new Promise((resolve) => {
        if (isDestroyed) return;
        // The player puts its frame in the place of this element.
        const place = host.appendChild(document.createElement("div"));
        player = new YT.Player(place, {
          videoId: videoID,
          width: "100%",
          height: "100%",
          // The start goes to the player itself: a seek on a video that did not start yet would play it.
          playerVars: { playsinline: 1, rel: 0, start: Math.floor(startTime), origin: location.origin },
          events: { onReady: () => resolve(), onError: (event) => onError(event.data) },
        });
      }),
  );

  return {
    whenReady,
    currentTime: () => player.getCurrentTime() ?? 0,
    duration: () => player.getDuration() ?? 0,
    isPlaying: () => runningStates.includes(player.getPlayerState()),
    play: () => player.playVideo(),
    pause: () => player.pauseVideo(),
    seek: (seconds) => player.seekTo(seconds, true),
    setRate: (rate) => player.setPlaybackRate(rate),
    destroy() {
      isDestroyed = true;
      player?.destroy();
      host.replaceChildren();
    },
  };
}
