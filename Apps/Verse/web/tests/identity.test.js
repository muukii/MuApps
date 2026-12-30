import assert from "node:assert/strict";
import { test } from "node:test";

import { identityKey, randomRecordName, recordIdentity } from "../src/library/identity.js";

// The expected names come from a second writing of `VerseRecordIdentity.swift` in Python
// (hashlib and uuid), not from the app itself: there is no Swift on the machine that made them.
const video = "6B7E7E00-451C-8E04-BF99-51720B4BAFA5";
const playlist = "0F1E2D3C-4B5A-4978-8695-A4B3C2D1E0F9";

test("a YouTube video gets the name that the app gives it", async () => {
  assert.equal(await recordIdentity(identityKey.youtubeVideo("dQw4w9WgXcQ")), video);
});

test("the progress and the transcript of a video are named from the video's name", async () => {
  assert.equal(await recordIdentity(identityKey.progress(video)), "1C46DF55-C97D-8F89-952A-D43B8B7A9254");
  assert.equal(await recordIdentity(identityKey.transcript(video)), "AA1A4461-A175-8383-A163-8621FFB9B923");
});

test("a playlist entry is named from its playlist and its video", async () => {
  assert.equal(
    await recordIdentity(identityKey.playlistEntry(playlist, video)),
    "BA313043-FB62-8847-BF82-D3EA39D8E9A2",
  );
});

test("a name is a UUID of version 8 in capitals, as Swift writes it", async () => {
  const name = await recordIdentity("anything");
  assert.match(name, /^[0-9A-F]{8}-[0-9A-F]{4}-8[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$/);
});

test("a random name is in capitals too", () => {
  assert.match(randomRecordName(), /^[0-9A-F]{8}-[0-9A-F]{4}-4[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$/);
  assert.notEqual(randomRecordName(), randomRecordName());
});
