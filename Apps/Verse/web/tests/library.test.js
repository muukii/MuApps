import assert from "node:assert/strict";
import { test } from "node:test";
import { Library } from "../src/library/library.js";

const video = (id, properties = {}) => ({
  type: "video",
  id,
  videoID: id.toLowerCase(),
  title: `Video ${id}`,
  author: null,
  createdAt: 0,
  sortOrder: null,
  duration: null,
  ...properties,
});
const progress = (videoRecordName, playedAt) => ({ type: "progress", id: `P-${videoRecordName}`, videoRecordName, playedAt, position: 10 });
const ids = (models) => models.map((model) => model.id);

function libraryOf(...records) {
  const library = new Library();
  library.apply({ records });
  return library;
}

test("the manual order is the app's: by sort key, then by name, and items without a key last", () => {
  const library = libraryOf(
    video("C", { sortOrder: "m" }),
    video("A", { sortOrder: "t" }),
    video("B", { sortOrder: "m" }),
    video("E", { createdAt: 1 }),
    video("D", { createdAt: 2 }),
  );

  assert.deepEqual(ids(library.videos()), ["B", "C", "A", "D", "E"]);
});

test("sort keys compare by character, so an uppercase key comes before a lowercase one", () => {
  const library = libraryOf(video("A", { sortOrder: "a" }), video("B", { sortOrder: "Z" }));

  assert.deepEqual(ids(library.videos()), ["B", "A"]);
});

test("last played puts the latest first and the videos never played after them, newest first", () => {
  const library = libraryOf(
    video("A", { createdAt: 5 }),
    video("B", { createdAt: 9 }),
    video("C"),
    video("D"),
    progress("C", 100),
    progress("D", 200),
  );

  assert.deepEqual(ids(library.videos({ sort: "lastPlayed" })), ["D", "C", "B", "A"]);
});

test("date added puts the newest first", () => {
  const library = libraryOf(video("A", { createdAt: 1 }), video("B", { createdAt: 3 }), video("C", { createdAt: 2 }));

  assert.deepEqual(ids(library.videos({ sort: "dateAdded" })), ["B", "C", "A"]);
});

test("a search looks in the title and the author, in any letter case", () => {
  const library = libraryOf(
    video("A", { title: "Morning News" }),
    video("B", { title: "Lecture", author: "The NEWS desk" }),
    video("C", { title: "Podcast" }),
    video("D", { title: null, videoID: "newsreel-id" }),
  );

  assert.deepEqual(ids(library.videos({ sort: "dateAdded", query: " news " })).sort(), ["A", "B", "D"]);
});

test("playlists are listed by their last change, and their videos by the order of the entries", () => {
  const entry = (id, order, videoRecordName) => ({ type: "playlistEntry", id, order, playlistRecordName: "L1", videoRecordName });
  const library = libraryOf(
    { type: "playlist", id: "L1", name: "One", updatedAt: 1 },
    { type: "playlist", id: "L2", name: "Two", updatedAt: 2 },
    video("A"),
    video("B"),
    video("C"),
    entry("E3", 1, "A"),
    entry("E2", 0, "B"),
    entry("E1", 1, "C"),
    entry("E4", 2, "NOT-HERE-YET"),
  );

  assert.deepEqual(ids(library.playlists()), ["L2", "L1"]);
  assert.deepEqual(ids(library.playlistVideos("L1")), ["B", "C", "A"]);
  assert.deepEqual(ids(library.playlistVideos("L1", { query: "video c" })), ["C"]);
  assert.deepEqual(library.playlistVideos("L2"), []);
});

test("a video knows its progress, its transcript and its bookmarks in the order of time", () => {
  const bookmark = (id, startTime) => ({ type: "bookmark", id, videoRecordName: "A", startTime, endTime: startTime + 1 });
  const library = libraryOf(
    video("A"),
    progress("A", 100),
    { type: "transcript", id: "T", videoRecordName: "A" },
    bookmark("B2", 20),
    bookmark("B1", 5),
    { ...bookmark("B3", 1), videoRecordName: "OTHER" },
  );

  assert.equal(library.progress("A").playedAt, 100);
  assert.equal(library.transcript("A").id, "T");
  assert.deepEqual(ids(library.bookmarks("A")), ["B1", "B2"]);
  assert.equal(library.progress("OTHER"), null);
});

test("applying changes replaces and removes records and says that the library changed", () => {
  const library = libraryOf(video("A"), video("B"));
  let changes = 0;
  library.addEventListener("change", () => changes++);

  library.apply({ records: [video("A", { title: "Renamed" })], deletedRecordNames: ["B"] });

  assert.equal(library.video("A").title, "Renamed");
  assert.equal(library.video("B"), null);
  assert.equal(changes, 1);
});

test("a name gives nothing when the record is of another type", () => {
  const library = libraryOf(video("A"));

  assert.equal(library.playlist("A"), null);
});

test("applying nothing new says nothing, so a sync without changes draws nothing again", () => {
  const library = libraryOf(video("A"));
  let changes = 0;
  library.addEventListener("change", () => changes++);

  library.apply({ records: [], deletedRecordNames: [] });
  library.apply({ deletedRecordNames: ["NOT-HERE"] });

  assert.equal(changes, 0);
});

test("a part of a video that is replaced or removed is no longer found", () => {
  const library = libraryOf(video("A"), video("B"), progress("A", 100));

  library.apply({ records: [{ ...progress("B", 200), id: "P-A" }] });
  assert.equal(library.progress("A"), null);
  assert.equal(library.progress("B").playedAt, 200);

  library.apply({ deletedRecordNames: ["P-A"] });
  assert.equal(library.progress("B"), null);
});

test("a bookmark is found by its own name, and nothing else is", () => {
  const bookmark = { type: "bookmark", id: "B1", videoRecordName: "A", startTime: 1, endTime: 2, text: "one", createdAt: 0 };
  const library = libraryOf(video("A"), bookmark);

  assert.equal(library.bookmark("B1"), bookmark);
  assert.equal(library.bookmark("A"), null);
});

test("of two records of progress for one video the newest counts, whichever was read last", () => {
  const older = { ...progress("A", 100), id: "P1", position: 11 };
  const newer = { ...progress("A", 200), id: "P2", position: 22 };
  const library = libraryOf(video("A"), older, newer);
  assert.equal(library.progress("A").position, 22);

  library.apply({ records: [{ ...newer }] });
  assert.equal(library.progress("A").position, 22);
  library.apply({ records: [{ ...older }] });
  assert.equal(library.progress("A").position, 22);
});
