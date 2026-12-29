import { icons, placeButton } from "../controls/button.js";
import { bookmarkMatchesCue, formatTime } from "../library/subtitle.js";
import { mediaPlayer } from "../player/media-player.js";
import { PlayerModel, playbackRates } from "../player/player-model.js";
import { youTubePlayer } from "../player/youtube-player.js";
import { TranscriptView } from "./transcript-view.js";

/** The seconds that the two buttons beside Play move. The app starts with the same. */
const step = 3;

/** What YouTube's number for a failure means to the reader. */
function youTubeFailure(code) {
  switch (code) {
    case 101:
    case 150:
      return "The owner of this video does not allow it on other sites. Watch it in the app or on YouTube.";
    case 100:
      return "This video is no longer on YouTube.";
    default:
      return `YouTube could not play this video (error ${code}).`;
  }
}

/** One video with its controls and its subtitles. */
export class PlayerView {
  #library;
  #onSignInExpired;
  #session = null;
  #video = null;
  #model = null;
  #player = null;
  #cues = [];
  #isDragging = false;
  #isChangingBookmark = false;
  /** Counts every opening and closing, so that work that began for an earlier video can tell. */
  #turn = 0;

  #root = document.querySelector("#player");
  #stage = document.querySelector("#stage");
  #note = document.querySelector("#stage-note");
  #seek = document.querySelector("#seek");
  #timeNow = document.querySelector("#time-now");
  #timeLength = document.querySelector("#time-length");
  #repeatNote = document.querySelector("#repeat-note");
  #transcript;
  #buttons;

  constructor({ library, onLeave, onSignInExpired }) {
    this.#library = library;
    this.#onSignInExpired = onSignInExpired;
    this.#transcript = new TranscriptView({
      onSeek: (seconds) => this.#model?.seek(seconds),
      onRemoveBookmark: (id) => this.#change(() => this.#session.deleteBookmark(id)),
    });

    const quiet = { ...Semantics.button("quiet", "row"), iconOnly: true };
    const option = Semantics.button("secondary", "row");
    this.#buttons = {
      leave: placeButton("#leave", { ...quiet, label: "Back to the list", icon: icons.leave, onPress: onLeave }),
      previousLine: placeButton("#previous-line", {
        ...quiet,
        label: "Previous line",
        icon: icons.previousLine,
        onPress: () => this.#model?.seekToPreviousCue(),
      }),
      back: placeButton("#back", { ...quiet, label: `Back ${step} seconds`, icon: icons.back, onPress: () => this.#model?.seekBy(-step) }),
      play: placeButton("#play", {
        ...Semantics.button("primary", "page"),
        iconOnly: true,
        label: "Play",
        icon: icons.play,
        onPress: () => this.#model?.togglePlay(),
      }),
      forward: placeButton("#forward", {
        ...quiet,
        label: `Forward ${step} seconds`,
        icon: icons.forward,
        onPress: () => this.#model?.seekBy(step),
      }),
      nextLine: placeButton("#next-line", { ...quiet, label: "Next line", icon: icons.nextLine, onPress: () => this.#model?.seekToNextCue() }),
      rate: placeButton("#rate", { ...option, label: "1×", onPress: () => this.#nextRate() }),
      loop: placeButton("#loop", {
        ...option,
        chosen: true,
        label: "Loop",
        icon: icons.loop,
        onPress: () => this.#model?.setLooping(!this.#model.isLooping),
      }),
      repeat: placeButton("#repeat", { ...option, chosen: false, label: "Repeat This", onPress: () => this.#toggleRepeat() }),
      bookmark: placeButton("#bookmark", {
        ...option,
        chosen: false,
        label: "Bookmark",
        icon: icons.bookmark,
        onPress: () => this.#toggleBookmark(),
      }),
    };

    // The button knows one drawing. A second one stands in for it while the video plays.
    const pause = ActionButton.create({
      ...Semantics.button("primary", "page"),
      iconOnly: true,
      label: "Pause",
      icon: icons.pause,
      onPress: () => this.#model?.togglePlay(),
    });
    pause.element.hidden = true;
    this.#buttons.play.element.after(pause.element);
    this.#buttons.pause = pause;

    this.#followSeekBar();
    library.addEventListener("change", () => this.#drawBookmarks());
    document.addEventListener("keydown", (event) => this.#press(event));
    // A tab that is put away may never come back, so the place is saved now.
    document.addEventListener("visibilitychange", () => {
      if (document.visibilityState === "hidden") this.#model?.flushProgress();
    });
    window.addEventListener("pagehide", () => this.#model?.flushProgress());
    DesignPlayground.continuousCorners(this.#root);
  }

  /** Shows a video of the library and gets it ready to play from where it was left. */
  async open(session, video) {
    this.close();
    this.#session = session;
    this.#video = video;
    this.#root.hidden = false;
    document.querySelector("#player-title").textContent = video.title ?? video.videoID;
    document.querySelector("#player-author").textContent = video.author ?? "";
    this.#buttons.bookmark.element.hidden = !session.canWrite;
    this.#drawBookmarks();

    const kind = video.source === "youtube" ? "youtube" : video.mediaKind === "video" ? "video" : "audio";
    this.#stage.dataset.kind = kind;
    const startTime = this.#library.progress(video.id)?.position ?? 0;
    const turn = this.#turn;
    const isStillOpen = () => this.#turn === turn;

    session.loadTranscript(video.id).then(
      (transcript) => isStillOpen() && this.#setCues(transcript?.cues ?? []),
      (error) => {
        if (!isStillOpen()) return;
        this.#transcript.setFailed();
        this.#followFailure(error);
      },
    );

    if (kind === "youtube") {
      this.#player = youTubePlayer(this.#stage, {
        videoID: video.videoID,
        startTime,
        onError: (code) => this.#say(youTubeFailure(code)),
      });
    } else {
      let address = null;
      let failure = null;
      try {
        address = await session.mediaURL(video.id);
      } catch (error) {
        failure = error;
      }
      if (!isStillOpen()) return;
      if (failure) {
        this.#say(`The page could not ask iCloud for the file (${failure.code ?? failure.message}).`);
        this.#followFailure(failure);
        return;
      }
      if (!address) {
        this.#say("Media Unavailable. The original file is not in iCloud.");
        return;
      }
      this.#player = mediaPlayer(this.#stage, {
        kind,
        address,
        startTime,
        onError: () => this.#say("The file could not be loaded. Go back to the list and open it again."),
        onEnded: () => this.#model?.playerEnded(),
      });
    }

    const model = new PlayerModel({
      player: this.#player,
      cues: this.#cues,
      initialTime: startTime,
      saveProgress: (position, duration) => session.saveProgress(video.id, position, duration),
    });
    model.addEventListener("time", () => this.#drawTime());
    model.addEventListener("cue", () => this.#drawCue());
    model.addEventListener("change", () => this.#drawState());
    // The save at the end of a video can fail after the next one is open. That is not said there.
    model.addEventListener("savefailure", () => {
      if (!isStillOpen()) return;
      const { code, message } = model.lastSaveError;
      this.#say(`The place in this video could not be saved to iCloud (${code ?? message}).`);
      this.#followFailure(model.lastSaveError);
    });
    this.#model = model;
    this.#drawState();
    this.#drawTime();
    model.start().catch((error) => isStillOpen() && this.#say(error.message));
  }

  /** Leaves the video and saves the place in it. */
  close() {
    this.#turn += 1;
    this.#model?.stop();
    this.#player?.destroy();
    this.#model = null;
    this.#player = null;
    this.#session = null;
    this.#video = null;
    this.#cues = [];
    this.#root.hidden = true;
    this.#note.hidden = true;
    this.#stage.replaceChildren();
    this.#transcript.reset();
    this.#drawState();
    this.#drawTime();
  }

  // MARK: - Actions

  #setCues(cues) {
    this.#cues = cues;
    this.#transcript.setCues(cues);
    this.#model?.setCues(cues);
    this.#drawCue();
  }

  #nextRate() {
    const model = this.#model;
    if (!model) return;
    model.setRate(playbackRates[(playbackRates.indexOf(model.rate) + 1) % playbackRates.length]);
  }

  #toggleRepeat() {
    const model = this.#model;
    if (!model) return;
    if (model.repeatRange) model.clearRepeat();
    else if (model.currentCueIndex >= 0) model.repeatCue(model.currentCueIndex);
  }

  async #toggleBookmark() {
    const cue = this.#cues[this.#model?.currentCueIndex ?? -1];
    // A second press while iCloud still answers the first would undo it.
    if (!cue || this.#isChangingBookmark) return;
    this.#isChangingBookmark = true;
    try {
      await this.#change(() => this.#session.toggleBookmark(this.#video.id, cue));
    } finally {
      this.#isChangingBookmark = false;
    }
  }

  /** Runs a change of the library, and says so when iCloud refuses it. */
  async #change(work) {
    try {
      await work();
    } catch (error) {
      this.#say(`The change could not be saved to iCloud (${error.code ?? error.message}).`);
      this.#followFailure(error);
    }
  }

  /** A sign-in that iCloud ended shows in whatever request comes next. The page then leads back to the sign-in. */
  #followFailure(error) {
    if (error?.code === "AUTHENTICATION_REQUIRED") this.#onSignInExpired();
  }

  #say(text) {
    this.#note.textContent = text;
    this.#note.hidden = false;
  }

  #press(event) {
    const model = this.#model;
    const isTyping = event.target.closest?.("input, textarea, [role=slider], ui-segmented-control");
    if (!model || isTyping || event.metaKey || event.ctrlKey || event.altKey) return;

    switch (event.key) {
      case " ":
        // On a button, the space bar presses that button.
        if (event.target.closest("button, a")) return;
        model.togglePlay();
        break;
      case "ArrowLeft":
        model.seekBy(-step);
        break;
      case "ArrowRight":
        model.seekBy(step);
        break;
      default:
        return;
    }
    event.preventDefault();
  }

  // MARK: - The bar of the position

  #followSeekBar() {
    const bar = this.#seek;
    const timeAt = (event) => {
      const { left, width } = bar.getBoundingClientRect();
      return Math.min(Math.max((event.clientX - left) / width, 0), 1) * (this.#model?.duration ?? 0);
    };
    bar.addEventListener("pointerdown", (event) => {
      if (!(this.#model?.duration > 0)) return;
      bar.setPointerCapture(event.pointerId);
      this.#isDragging = true;
      this.#drawPosition(timeAt(event));
    });
    bar.addEventListener("pointermove", (event) => {
      if (this.#isDragging) this.#drawPosition(timeAt(event));
    });
    // The video moves once, where the pointer lets go: every step on the way would make YouTube load.
    bar.addEventListener("pointerup", (event) => {
      if (!this.#isDragging) return;
      this.#isDragging = false;
      this.#model?.seek(timeAt(event));
    });
    bar.addEventListener("pointercancel", () => {
      this.#isDragging = false;
      this.#drawTime();
    });
    bar.addEventListener("keydown", (event) => {
      const change = { ArrowLeft: -step, ArrowDown: -step, ArrowRight: step, ArrowUp: step }[event.key];
      if (!change || !this.#model) return;
      event.preventDefault();
      this.#model.seekBy(change);
    });
  }

  // MARK: - Drawing

  #drawTime() {
    if (!this.#isDragging) this.#drawPosition(this.#model?.currentTime ?? 0);
    if (this.#model) this.#transcript.update(this.#model.currentCueIndex, this.#model.currentTime);
  }

  #drawPosition(time) {
    const duration = this.#model?.duration ?? 0;
    this.#seek.style.setProperty("--played", duration > 0 ? `${(time / duration) * 100}%` : "0%");
    const text = formatTime(time);
    if (text === this.#timeNow.textContent) return;
    this.#timeNow.textContent = text;
    this.#seek.setAttribute("aria-valuenow", String(Math.floor(time)));
    this.#seek.setAttribute("aria-valuetext", text);
  }

  #drawCue() {
    const index = this.#model?.currentCueIndex ?? -1;
    const cue = this.#cues[index];
    if (this.#model) this.#transcript.update(index, this.#model.currentTime);
    this.#buttons.repeat.setDisabled(!cue && !this.#model?.repeatRange);
    this.#buttons.bookmark.setDisabled(!cue || cue.text === "");
    this.#buttons.bookmark.setChosen(Boolean(cue) && this.#bookmarks().some((bookmark) => bookmarkMatchesCue(bookmark, cue)));
  }

  #drawBookmarks() {
    if (!this.#video) return;
    this.#transcript.setBookmarks(this.#bookmarks(), this.#session.canWrite);
    this.#drawCue();
  }

  #bookmarks() {
    return this.#video ? this.#library.bookmarks(this.#video.id) : [];
  }

  /** Everything that is not the time: whether it plays, how long it is, the speed, the loop and the repeat. */
  #drawState() {
    const model = this.#model;
    const { play, pause, rate, loop, repeat, previousLine, back, forward, nextLine } = this.#buttons;
    const isReady = model?.isReady ?? false;

    const [shown, other] = model?.isPlaying ? [pause, play] : [play, pause];
    const hadFocus = other.button === document.activeElement;
    other.element.hidden = true;
    shown.element.hidden = false;
    if (hadFocus) shown.button.focus();
    for (const button of [play, pause, rate, loop, previousLine, back, forward, nextLine]) button.setDisabled(!isReady);

    const speed = model?.rate ?? 1;
    rate.setLabel(`${speed}×`);
    rate.button.setAttribute("aria-label", `Speed, ${speed} times`);
    loop.setChosen(model?.isLooping ?? true);
    repeat.setChosen(Boolean(model?.repeatRange));
    const range = model?.repeatRange;
    this.#repeatNote.textContent = range ? `Repeating ${formatTime(range.start)} to ${formatTime(range.end)}` : "";

    const duration = model?.duration ?? 0;
    this.#timeLength.textContent = duration > 0 ? formatTime(duration) : "";
    this.#seek.setAttribute("aria-valuemax", String(Math.floor(duration)));
    this.#seek.toggleAttribute("aria-disabled", !(duration > 0));
    this.#drawCue();
  }
}
