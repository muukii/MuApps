import assert from "node:assert/strict";
import { test } from "node:test";

import { decodeRecord, encodeFields, recordTypeOf, requireComplete, requireRecordName, WireError } from "../src/library/schema.js";

const video = "6B7E7E00-451C-8E04-BF99-51720B4BAFA5";
const playlist = "0F1E2D3C-4B5A-4978-8695-A4B3C2D1E0F9";

/** A record as CloudKit JS gives it. */
function record(recordType, fields, recordName = "11111111-2222-4333-8444-555555555555") {
  return { recordName, recordType, recordChangeTag: "tag", fields };
}

/** Everything a new record of each type holds. */
const complete = {
  video: {
    videoID: "dQw4w9WgXcQ",
    url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
    title: "A title",
    author: "An author",
    thumbnailURL: "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg",
    createdAt: 1_700_000_000_000,
    source: "youtube",
    mediaKind: "video",
    fileExtension: "mp4",
    sortOrder: "m",
    duration: 212.5,
  },
  transcript: { videoRecordName: video, revision: "R", updatedAt: 1_700_000_000_000 },
  progress: { videoRecordName: video, position: 61.25, playedAt: 1_700_000_000_000 },
  playlist: { name: "Listening", createdAt: 1_700_000_000_000, updatedAt: 1_700_000_100_000 },
  playlistEntry: { order: 2, addedAt: 1_700_000_000_000, playlistRecordName: playlist, videoRecordName: video },
  bookmark: { startTime: 1.5, endTime: 4, text: "it's", createdAt: 1_700_000_000_000, videoRecordName: video },
};

for (const [type, values] of Object.entries(complete)) {
  test(`a ${type} that is saved comes back the same`, () => {
    requireComplete(type, values);
    const model = decodeRecord(record(recordTypeOf(type), encodeFields(type, values)));
    assert.equal(model.type, type);
    assert.equal(model.id, "11111111-2222-4333-8444-555555555555");
    assert.equal(model.changeTag, "tag");
    for (const [name, value] of Object.entries(values)) assert.equal(model[name], value);
  });
}

test("the record types are those of the app", () => {
  assert.deepEqual(Object.keys(complete).map(recordTypeOf), [
    "VerseVideo",
    "VerseTranscript",
    "VersePlaybackProgress",
    "VersePlaylist",
    "VersePlaylistEntry",
    "VerseSubtitleBookmark",
  ]);
});

test("a relationship is stored under the app's key, as a string", () => {
  assert.deepEqual(encodeFields("playlistEntry", { playlistRecordName: playlist, videoRecordName: video }), {
    playlistID: { value: playlist, type: "STRING" },
    videoID: { value: video, type: "STRING" },
  });
  assert.equal(encodeFields("video", { videoID: "dQw4w9WgXcQ" }).videoID.value, "dQw4w9WgXcQ");
});

test("every field says its type, so a whole number stays a DOUBLE", () => {
  assert.deepEqual(encodeFields("progress", { position: 12, playedAt: 1_700_000_000_000 }), {
    position: { value: 12, type: "DOUBLE" },
    playedAt: { value: 1_700_000_000_000, type: "TIMESTAMP" },
  });
  assert.deepEqual(encodeFields("playlistEntry", { order: 3 }), { order: { value: 3, type: "INT64" } });
});

test("only the given properties are encoded", () => {
  assert.deepEqual(Object.keys(encodeFields("video", { duration: 10 })), ["duration"]);
});

test("a value of the wrong kind is not encoded", () => {
  assert.throws(() => encodeFields("progress", { position: "12" }), TypeError);
  assert.throws(() => encodeFields("progress", { position: Number.NaN }), TypeError);
  assert.throws(() => encodeFields("progress", { playedAt: 1.5 }), TypeError);
  assert.throws(() => encodeFields("playlistEntry", { order: 1.5 }), TypeError);
  assert.throws(() => encodeFields("bookmark", { videoRecordName: "" }), TypeError);
  assert.throws(() => encodeFields("bookmark", { text: null }), TypeError);
});

test("a relationship is written only as the name of a record: a UUID in capitals", () => {
  assert.throws(() => encodeFields("bookmark", { videoRecordName: "not-a-uuid" }), TypeError);
  assert.throws(() => encodeFields("bookmark", { videoRecordName: video.toLowerCase() }), TypeError);
  assert.doesNotThrow(() => requireRecordName(video));
  assert.throws(() => requireRecordName(`${video} `), TypeError);
  assert.throws(() => requireRecordName(undefined), TypeError);
});

test("a property that the type does not have is not encoded", () => {
  assert.throws(() => encodeFields("progress", { videoID: video }), TypeError);
  assert.throws(() => encodeFields("video", { original: {} }), TypeError);
});

test("a new record needs every required property", () => {
  assert.throws(() => requireComplete("bookmark", { startTime: 1, endTime: 2, text: "", createdAt: 1 }), TypeError);
  requireComplete("progress", { videoRecordName: video, playedAt: 1 });
});

test("a field that is absent is null", () => {
  const model = decodeRecord(
    record("VerseVideo", {
      videoID: { value: "local-1" },
      url: { value: "" },
      createdAt: { value: 1 },
      source: { value: "importedFile" },
    }),
  );
  assert.equal(model.url, "");
  for (const name of ["title", "author", "thumbnailURL", "mediaKind", "fileExtension", "sortOrder", "duration", "original"]) {
    assert.equal(model[name], null);
  }
});

test("an asset gives its address and its size", () => {
  const fields = {
    ...encodeFields("transcript", complete.transcript),
    document: { value: { downloadURL: "https://example.invalid/${f}", size: 1234, fileChecksum: "c" }, type: "ASSETID" },
  };
  assert.deepEqual(decodeRecord(record("VerseTranscript", fields)).document, {
    downloadURL: "https://example.invalid/${f}",
    size: 1234,
  });
});

test("a record without a required field is refused", () => {
  const fields = encodeFields("progress", { position: 3 });
  assert.throws(() => decodeRecord(record("VersePlaybackProgress", fields)), (error) => {
    assert.ok(error instanceof WireError);
    assert.equal(error.recordType, "VersePlaybackProgress");
    assert.equal(error.recordName, "11111111-2222-4333-8444-555555555555");
    return true;
  });
});

test("a record with a field of the wrong kind is refused", () => {
  const fields = { ...encodeFields("progress", complete.progress), position: { value: "61" } };
  assert.throws(() => decodeRecord(record("VersePlaybackProgress", fields)), WireError);
});

test("a record with an empty relationship is refused", () => {
  const fields = { ...encodeFields("bookmark", complete.bookmark), videoID: { value: "" } };
  assert.throws(() => decodeRecord(record("VerseSubtitleBookmark", fields)), WireError);
});

test("a record type that the page does not show is passed over", () => {
  assert.equal(decodeRecord(record("VerseTranscriptionSession", { duration: { value: 1 } })), null);
  assert.equal(decodeRecord(record("SomethingNew", {})), null);
});
