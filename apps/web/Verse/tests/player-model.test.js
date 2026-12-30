import assert from "node:assert/strict";
import { test } from "node:test";
import { PlayerModel, progressInterval } from "../src/player/player-model.js";

const cues = [
  { id: 0, startTime: 2, endTime: 4, text: "one", words: null },
  { id: 1, startTime: 5, endTime: 8, text: "two", words: null },
  { id: 2, startTime: 9, endTime: 11, text: "three", words: null },
];

/** A player whose time the test moves by hand. A seek arrives only when the test says so. */
class FakePlayer {
  whenReady = Promise.resolve();
  time = 0;
  length = 100;
  playing = false;
  rate = 1;
  seeks = [];
  arrivesAtOnce = true;

  currentTime = () => this.time;
  duration = () => this.length;
  isPlaying = () => this.playing;
  play = () => (this.playing = true);
  pause = () => (this.playing = false);
  setRate = (rate) => (this.rate = rate);
  seek = (seconds) => {
    this.seeks.push(seconds);
    if (this.arrivesAtOnce) this.time = seconds;
  };
}

async function started(options = {}) {
  const player = new FakePlayer();
  Object.assign(player, options.player);
  const clock = { now: 0 };
  const saves = [];
  const model = new PlayerModel({
    player,
    cues,
    now: () => clock.now,
    saveProgress: async (position, duration) => saves.push([position, duration]),
    ...options.model,
  });
  const events = [];
  for (const type of ["time", "cue", "change"]) model.addEventListener(type, () => events.push(type));
  await model.start();
  // The test drives the loop itself.
  await model.stop();
  saves.length = 0;
  events.length = 0;
  const playTo = (time) => {
    player.playing = true;
    player.time = time;
    model.tick();
  };
  return { player, model, clock, saves, events, playTo };
}

test("the model is ready once the player is, with its length", async () => {
  const { model } = await started();

  assert.equal(model.isReady, true);
  assert.equal(model.duration, 100);
  assert.equal(model.isLooping, true);
  assert.equal(model.currentCueIndex, -1);
});

test("a tick follows the time of the player and the cue that is being said", async () => {
  const { model, events, playTo } = await started();

  playTo(2.5);
  assert.equal(model.currentTime, 2.5);
  assert.equal(model.currentCueIndex, 0);
  assert.deepEqual(events, ["change", "time", "cue"]);

  // A cue stays the current one through the gap after it.
  playTo(4.5);
  assert.equal(model.currentCueIndex, 0);
  playTo(5);
  assert.equal(model.currentCueIndex, 1);
});

test("a length that the player learns later is taken over", async () => {
  const { player, model } = await started({ player: { length: 0 } });
  assert.equal(model.duration, 0);

  player.length = 240;
  model.tick();
  assert.equal(model.duration, 240);
});

test("a player that starts further in shows that place until it plays, although it says 0", async () => {
  const { model, playTo } = await started({ model: { initialTime: 7 } });

  model.tick();
  assert.equal(model.currentTime, 7);
  assert.equal(model.currentCueIndex, 1);

  playTo(7.2);
  assert.equal(model.currentTime, 7.2);
});

test("a seek shows the new time at once and ignores the player until it arrives", async () => {
  const { player, model, clock, playTo } = await started({ player: { arrivesAtOnce: false } });
  playTo(3);

  model.seek(50);
  assert.equal(model.currentTime, 50);
  assert.deepEqual(player.seeks, [50]);

  model.tick();
  assert.equal(model.currentTime, 50);

  player.time = 50.1;
  model.tick();
  assert.equal(model.currentTime, 50.1);

  // A player that never arrives is believed again after a second.
  model.seek(80);
  clock.now += 1_000;
  model.tick();
  assert.equal(model.currentTime, 50.1);
});

test("a seek stays inside the video", async () => {
  const { player, model } = await started();

  model.seek(-5);
  model.seek(500);
  assert.deepEqual(player.seeks, [0, 100]);
});

test("a video that loops goes back to the start just before its end", async () => {
  const { player, model, playTo } = await started();

  playTo(99.4);
  assert.deepEqual(player.seeks, []);
  playTo(99.5);
  assert.deepEqual(player.seeks, [0]);
  assert.equal(model.currentTime, 0);
});

test("a video that does not loop plays to its end", async () => {
  const { player, model, playTo } = await started();
  model.setLooping(false);

  playTo(99.9);
  assert.deepEqual(player.seeks, []);
  assert.equal(model.currentTime, 99.9);
});

test("a cue that repeats runs to the start of the next cue and then starts again", async () => {
  const { player, model, playTo } = await started();

  model.repeatCue(0);
  assert.deepEqual(model.repeatRange, { start: 2, end: 5 });
  assert.deepEqual(player.seeks, [2]);
  model.tick();

  playTo(4.9);
  assert.deepEqual(player.seeks, [2]);
  playTo(5);
  assert.deepEqual(player.seeks, [2, 2]);
  assert.equal(player.playing, true);
});

test("the last cue repeats to its own end", async () => {
  const { model } = await started();

  model.repeatCue(2);
  assert.deepEqual(model.repeatRange, { start: 9, end: 11 });
});

test("without the loop a repeated cue goes back once and waits", async () => {
  const { player, model, playTo } = await started();
  model.setLooping(false);
  model.repeatCue(0);
  model.tick();

  playTo(5);
  assert.deepEqual(player.seeks, [2, 2]);
  assert.equal(player.playing, false);

  model.clearRepeat();
  assert.equal(model.repeatRange, null);
});

test("previous goes to the start of the cue, and a second press goes to the cue before", async () => {
  const { player, model, playTo } = await started();
  playTo(7);

  model.seekToPreviousCue();
  model.seekToPreviousCue();
  assert.deepEqual(player.seeks, [5, 2]);
});

test("next goes to the cue that starts after now, and stays at the last one", async () => {
  const { player, model, playTo } = await started();

  model.seekToNextCue();
  model.tick();
  assert.deepEqual(player.seeks, [2]);

  playTo(10);
  model.seekToNextCue();
  assert.deepEqual(player.seeks, [2]);
});

test("the seconds buttons move from the time that is shown", async () => {
  const { player, model, playTo } = await started();
  playTo(10);

  model.seekBy(-3);
  model.seekBy(3);
  assert.deepEqual(player.seeks, [7, 10]);
});

test("subtitles that arrive later give the current cue at once", async () => {
  const { model, events, playTo } = await started({ model: { cues: [] } });
  playTo(6);
  events.length = 0;

  model.setCues(cues);
  assert.equal(model.currentCueIndex, 1);
  assert.deepEqual(events, ["cue"]);
});

test("play, pause and the speed go to the player", async () => {
  const { player, model } = await started();

  model.togglePlay();
  assert.equal(player.playing, true);
  model.togglePlay();
  assert.equal(player.playing, false);

  model.setRate(1.5);
  assert.equal(player.rate, 1.5);
  assert.equal(model.rate, 1.5);
});

test("the place is saved every thirty seconds while it moves", async () => {
  const { clock, saves, playTo } = await started();

  clock.now = progressInterval - 1;
  playTo(29);
  assert.deepEqual(saves, []);

  clock.now = progressInterval;
  playTo(30);
  assert.deepEqual(saves, [[30, 100]]);

  clock.now = progressInterval * 2 - 1;
  playTo(59);
  assert.equal(saves.length, 1);
});

test("a video that waits is not saved again, and is saved once it moves", async () => {
  const { clock, saves, playTo } = await started();
  clock.now = progressInterval;
  playTo(30);

  clock.now = progressInterval * 3;
  playTo(30.5);
  assert.equal(saves.length, 1);

  playTo(40);
  assert.deepEqual(saves.at(-1), [40, 100]);
});

test("leaving saves the place, but not when nothing moved", async () => {
  const { model, saves, playTo } = await started({ model: { initialTime: 20 } });

  await model.flushProgress();
  assert.deepEqual(saves, []);

  playTo(26);
  await model.flushProgress();
  assert.deepEqual(saves, [[26, 100]]);
});

test("a save that fails does not stop the loop and is tried again later", async () => {
  let shouldFail = true;
  const { model, clock, playTo } = await started({
    model: {
      saveProgress: async () => {
        if (shouldFail) throw new Error("offline");
      },
    },
  });

  playTo(30);
  await model.flushProgress();
  assert.equal(model.lastSaveError.message, "offline");

  shouldFail = false;
  clock.now = progressInterval * 2;
  playTo(60);
  await model.flushProgress();
  assert.equal(model.currentTime, 60);
  await new Promise((resolve) => setImmediate(resolve));
  assert.equal(model.lastSaveError, null);
});

test("the first save that fails is said once, and not again while it keeps failing", async () => {
  const { model, clock, playTo } = await started({
    model: {
      saveProgress: async () => {
        throw new Error("offline");
      },
    },
  });
  let failures = 0;
  model.addEventListener("savefailure", () => failures++);

  playTo(30);
  await model.flushProgress();
  clock.now = progressInterval * 2;
  playTo(60);
  await model.flushProgress();

  assert.equal(failures, 1);
});

test("before the player is there, the keys and the subtitles change nothing", async () => {
  const player = new FakePlayer();
  // YouTube's player has none of its functions until its script arrived.
  for (const name of ["isPlaying", "play", "pause", "seek", "setRate"]) {
    player[name] = () => {
      throw new TypeError("The player is not there yet.");
    };
  }
  const model = new PlayerModel({ player, cues, initialTime: 120, saveProgress: async () => {} });

  model.togglePlay();
  model.seek(5);
  model.seekBy(3);
  model.seekToCue(1);
  model.setRate(1.5);
  model.repeatCue(0);

  assert.equal(model.currentTime, 120);
  assert.equal(model.rate, 1);
  assert.equal(model.repeatRange, null);
});

test("a file that played to its end starts again when it loops, and stays there when it does not", async () => {
  const { player, model } = await started();
  player.time = 100;
  player.playing = false;

  model.playerEnded();
  assert.deepEqual(player.seeks, [0]);
  assert.equal(player.playing, true);

  model.setLooping(false);
  player.playing = false;
  model.playerEnded();
  assert.deepEqual(player.seeks, [0]);
  assert.equal(player.playing, false);
});

test("a repeated cue that reaches the end of the file starts again at the cue", async () => {
  const { player, model } = await started();
  model.repeatCue(2);
  player.seeks.length = 0;

  model.playerEnded();

  assert.deepEqual(player.seeks, [9]);
  assert.equal(player.playing, true);
});

test("a repeated last line that ends just before the end of the video starts again at the line, not at 0", async () => {
  const lastCues = [...cues, { id: 3, startTime: 90, endTime: 99.8, text: "four", words: null }];
  const { player, model, playTo } = await started({ model: { cues: lastCues } });
  model.repeatCue(3);
  playTo(90.1);
  player.seeks.length = 0;

  playTo(99.6);

  assert.deepEqual(player.seeks, [90]);
});
