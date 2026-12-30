// A port of the timing loop of `PlayerModel.swift`, without Step Mode.

import { currentCueIndex } from "../library/subtitle.js";

export const playbackRates = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];

/** How often the player is asked for its time, in milliseconds. */
export const tickInterval = 100;

/** How often the place in the video is saved, in milliseconds. */
export const progressInterval = 30_000;

/** A video that loops goes back this long before its end: at the end itself, YouTube shows other videos. */
const loopMargin = 0.5;

/** A player needs a moment to arrive after a seek. Until then it still says the old time. */
const seekTolerance = 1.5;
const seekTimeout = 1_000;

/** A second press of "previous" within this time of a cue's start goes to the cue before it. */
const previousCueGrace = 1;

/** The place is saved again only when it moved by more than this, in seconds. */
const minimumMove = 1;

/**
 * The time of a player and what follows from it: the current cue, the loop, the repeat of a
 * range, and when to save the place. It drives any player of this shape:
 *
 *     { whenReady, currentTime(), duration(), isPlaying(), play(), pause(), seek(seconds), setRate(rate) }
 *
 * Events: "time" when the time changed, "cue" when the current cue changed, "savefailure" when
 * the place could not be saved after it could before, "change" for the rest.
 */
export class PlayerModel extends EventTarget {
  #player;
  #cues;
  #initialTime;
  #saveProgress;
  #now;

  #timer = null;
  #isStopped = false;
  #isReady = false;
  #currentTime;
  #duration = 0;
  #isPlaying = false;
  #cueIndex = -1;
  #isLooping = true;
  #repeatRange = null;
  #rate = 1;

  /** A cued YouTube player says 0 until it plays, even when it will start further in. */
  #hasMoved = false;
  #pendingSeek = null;
  #lastSave;
  #lastSaveError = null;

  constructor({ player, cues = [], initialTime = 0, saveProgress = async () => {}, now = () => Date.now() }) {
    super();
    this.#player = player;
    this.#cues = cues;
    this.#initialTime = initialTime;
    this.#currentTime = initialTime;
    this.#saveProgress = saveProgress;
    this.#now = now;
    this.#cueIndex = currentCueIndex(cues, initialTime);
    this.#lastSave = { at: now(), position: initialTime };
  }

  get isReady() {
    return this.#isReady;
  }

  get currentTime() {
    return this.#currentTime;
  }

  get duration() {
    return this.#duration;
  }

  get isPlaying() {
    return this.#isPlaying;
  }

  /** The index of the cue that is being said, or -1 before the first one. */
  get currentCueIndex() {
    return this.#cueIndex;
  }

  get isLooping() {
    return this.#isLooping;
  }

  /** `{ start, end }` while a range repeats, or null. */
  get repeatRange() {
    return this.#repeatRange;
  }

  get rate() {
    return this.#rate;
  }

  /** Why the last save of the place failed, or null. */
  get lastSaveError() {
    return this.#lastSaveError;
  }

  // MARK: - The loop

  async start() {
    await this.#player.whenReady;
    if (this.#isStopped) return;
    this.#isReady = true;
    this.#lastSave.at = this.#now();
    this.#changed();
    this.tick();
    this.#timer = setInterval(() => this.tick(), tickInterval);
  }

  /** One step of the loop. */
  tick() {
    if (!this.#isReady) return;

    // YouTube knows the length only after it loaded the video, which can be after it is ready.
    const duration = this.#player.duration() || 0;
    const isPlaying = this.#player.isPlaying();
    if (isPlaying) this.#hasMoved = true;
    if (duration !== this.#duration || isPlaying !== this.#isPlaying) {
      this.#duration = duration;
      this.#isPlaying = isPlaying;
      this.#changed();
    }

    const time = this.#playerTime();
    if (time !== null) {
      const range = this.#repeatRange;
      if (range && time >= range.end) {
        this.seek(range.start);
        if (!this.#isLooping) this.#player.pause();
      } else if (this.#isLooping && duration > 0 && time >= duration - loopMargin) {
        // A repeated last line can end inside the margin. It starts again at the line.
        this.seek(range?.start ?? 0);
      } else {
        this.#setTime(time);
      }
    }

    if (this.#now() - this.#lastSave.at >= progressInterval) this.flushProgress();
  }

  /** Stops the loop and saves the place. */
  stop() {
    this.#isStopped = true;
    clearInterval(this.#timer);
    return this.flushProgress();
  }

  /**
   * Saves the place now, when it moved since the last save. The app saves every thirty seconds
   * whatever happened; the page does not, so that a video left open in a tab does not keep
   * writing to iCloud.
   */
  async flushProgress() {
    const position = this.#currentTime;
    if (!this.#isReady || Math.abs(position - this.#lastSave.position) <= minimumMove) return;
    this.#lastSave = { at: this.#now(), position };
    try {
      await this.#saveProgress(position, this.#duration);
      this.#lastSaveError = null;
    } catch (error) {
      // A save that failed must not stop the video. The next one tries again.
      const isFirstFailure = this.#lastSaveError === null;
      this.#lastSaveError = error;
      if (isFirstFailure) this.dispatchEvent(new Event("savefailure"));
    }
  }

  /**
   * For a player that stops at its end, as a file does. The loop of `tick` turns back shortly
   * before the end, but a tab in the background ticks too rarely to catch that moment.
   */
  playerEnded() {
    if (!this.#isReady) return;
    const start = this.#repeatRange?.start ?? 0;
    if (!this.#isLooping) {
      if (this.#repeatRange) this.seek(start);
      return;
    }
    this.seek(start);
    this.#player.play();
  }

  // MARK: - Controls

  setCues(cues) {
    this.#cues = cues;
    this.#setTime(this.#currentTime);
  }

  // The keyboard and the subtitles reach these before the player is there. They do nothing then.

  togglePlay() {
    if (!this.#isReady) return;
    if (this.#player.isPlaying()) this.#player.pause();
    else this.#player.play();
  }

  seek(seconds) {
    if (!this.#isReady) return;
    const target = Math.max(0, this.#duration > 0 ? Math.min(seconds, this.#duration) : seconds);
    this.#hasMoved = true;
    this.#pendingSeek = { target, at: this.#now() };
    this.#player.seek(target);
    this.#setTime(target);
  }

  seekBy(seconds) {
    this.seek(this.#currentTime + seconds);
  }

  seekToCue(index) {
    this.seek(this.#cues[index].startTime);
  }

  seekToPreviousCue() {
    const index = this.#cueIndex;
    if (index < 0) return;
    const hasJustStarted = this.#currentTime - this.#cues[index].startTime < previousCueGrace;
    this.seekToCue(hasJustStarted && index > 0 ? index - 1 : index);
  }

  seekToNextCue() {
    if (this.#cueIndex + 1 < this.#cues.length) this.seekToCue(this.#cueIndex + 1);
  }

  setRate(rate) {
    if (!this.#isReady) return;
    this.#rate = rate;
    this.#player.setRate(rate);
    this.#changed();
  }

  setLooping(isLooping) {
    this.#isLooping = isLooping;
    this.#changed();
  }

  /** Repeats one cue: from its start to the start of the next one, so that the gap after it is heard too. */
  repeatCue(index) {
    if (!this.#isReady) return;
    const cue = this.#cues[index];
    this.#repeatRange = { start: cue.startTime, end: this.#cues[index + 1]?.startTime ?? cue.endTime };
    this.seek(cue.startTime);
    this.#changed();
  }

  clearRepeat() {
    this.#repeatRange = null;
    this.#changed();
  }

  // MARK: - State

  /** The time that the player says, or null while it is still on its way to where it was sent. */
  #playerTime() {
    const reported = this.#player.currentTime();
    if (this.#pendingSeek) {
      const { target, at } = this.#pendingSeek;
      const hasArrived = Math.abs(reported - target) <= seekTolerance || this.#now() - at >= seekTimeout;
      if (!hasArrived) return null;
      this.#pendingSeek = null;
    }
    return this.#hasMoved ? reported : Math.max(reported, this.#initialTime);
  }

  #setTime(time) {
    if (time !== this.#currentTime) {
      this.#currentTime = time;
      this.dispatchEvent(new Event("time"));
    }
    const cueIndex = currentCueIndex(this.#cues, time);
    if (cueIndex !== this.#cueIndex) {
      this.#cueIndex = cueIndex;
      this.dispatchEvent(new Event("cue"));
    }
  }

  #changed() {
    this.dispatchEvent(new Event("change"));
  }
}
