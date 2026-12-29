import assert from "node:assert/strict";
import { test } from "node:test";
import { FakeDatabase } from "../src/cloud/fake-database.js";
import { LibraryZone } from "../src/cloud/zone.js";
import { identityKey, recordIdentity } from "../src/library/identity.js";
import { Library } from "../src/library/library.js";
import { LibrarySession } from "../src/library/session.js";

const videoName = "241D6BC5-E46A-801B-8940-CCFBDB82DB57";
const transcriptName = "0A0A0A0A-0000-4000-8000-000000000001";
const string = (value) => ({ value, type: "STRING" });
const timestamp = (value) => ({ value, type: "TIMESTAMP" });
const double = (value) => ({ value, type: "DOUBLE" });

const videoRecord = (fields = {}) => ({
  recordName: videoName,
  recordType: "VerseVideo",
  fields: {
    videoID: string("JKpsGXPqMd8"),
    url: string("https://www.youtube.com/watch?v=JKpsGXPqMd8"),
    createdAt: timestamp(1_000),
    source: string("youtube"),
    ...fields,
  },
});

const transcriptRecord = (downloadURL) => ({
  recordName: transcriptName,
  recordType: "VerseTranscript",
  fields: {
    videoID: string(videoName),
    revision: string("1"),
    updatedAt: timestamp(1_000),
    document: { value: { downloadURL, size: 10 }, type: "ASSETID" },
  },
});

const cue = { id: 0, startTime: 10, endTime: 14, text: "It's a start", words: null };

async function sessionOf(records, { canWrite = true, fetchAsset, now = () => 50_000 } = {}) {
  const database = new FakeDatabase({ records });
  const session = new LibrarySession({ zone: new LibraryZone(database, { canWrite }), library: new Library(), fetchAsset, now });
  await session.refresh();
  return { database, session, library: session.library };
}

const progressName = () => recordIdentity(identityKey.progress(videoName));

test("a refresh fills the library and follows later changes", async () => {
  const { database, session, library } = await sessionOf([videoRecord()]);
  assert.equal(library.video(videoName).videoID, "JKpsGXPqMd8");

  database.remoteSave(videoRecord({ title: string("A title") }));
  await session.refresh();
  assert.equal(library.video(videoName).title, "A title");

  database.remoteDelete(videoName);
  await session.refresh();
  assert.equal(library.video(videoName), null);
});

test("refreshes that overlap share one request", async () => {
  const { session } = await sessionOf([videoRecord()]);

  assert.equal(session.refresh(), session.refresh());
});

test("a record that cannot be read is set aside and the rest is still shown", async () => {
  const broken = { recordName: "BROKEN", recordType: "VersePlaylist", fields: { name: string("No dates") } };
  const { database, session, library } = await sessionOf([videoRecord(), broken]);

  assert.ok(library.video(videoName));
  assert.deepEqual(
    session.unreadableRecords.map(({ recordName, recordType }) => [recordName, recordType]),
    [["BROKEN", "VersePlaylist"]],
  );
  // The page leaves it as it is.
  assert.deepEqual(database.record("BROKEN").fields, broken.fields);

  database.remoteDelete("BROKEN");
  await session.refresh();
  assert.deepEqual(session.unreadableRecords, []);
});

test("a record type that the page does not show is skipped without a complaint", async () => {
  const { session, library } = await sessionOf([{ recordName: "S", recordType: "VerseTranscriptionSession", fields: {} }]);

  assert.deepEqual(session.unreadableRecords, []);
  assert.equal(library.isEmpty, true);
});

test("a library that is not in iCloud yet is empty and says so", async () => {
  const session = new LibrarySession({ zone: new LibraryZone(new FakeDatabase({ hasZone: false })), library: new Library() });
  await session.refresh();

  assert.equal(session.isZoneMissing, true);
  assert.equal(session.library.isEmpty, true);
});

test("the first save of a place makes the record that the app would make", async () => {
  const { database, session, library } = await sessionOf([videoRecord()]);

  assert.equal(await session.saveProgress(videoName, 42.5, 180), true);

  const saved = database.record(await progressName());
  assert.equal(saved.recordType, "VersePlaybackProgress");
  assert.deepEqual(saved.fields, { position: double(42.5), playedAt: timestamp(50_000), videoID: string(videoName) });
  assert.equal(library.progress(videoName).position, 42.5);
});

test("a later save changes the same record", async () => {
  let time = 50_000;
  const { database, session } = await sessionOf([videoRecord()], { now: () => time });
  await session.saveProgress(videoName, 42.5, 180);

  time = 80_000;
  assert.equal(await session.saveProgress(videoName, 72, 180), true);

  const saved = database.record(await progressName());
  assert.equal(saved.fields.position.value, 72);
  assert.equal(saved.fields.playedAt.value, 80_000);
  assert.equal(saved.fields.videoID.value, videoName);
});

test("a whole number of seconds is still saved as a DOUBLE", async () => {
  const { database, session } = await sessionOf([videoRecord()]);
  await session.saveProgress(videoName, 60, 180);

  assert.deepEqual(database.record(await progressName()).fields.position, double(60));
});

test("nothing is saved for the first five seconds, as in the app", async () => {
  const { database, session } = await sessionOf([videoRecord()]);

  assert.equal(await session.saveProgress(videoName, 5, 180), false);
  assert.equal(database.record(await progressName()), undefined);
});

test("nothing is saved when the page may not write", async () => {
  const { database, session } = await sessionOf([videoRecord()], { canWrite: false });

  assert.equal(await session.saveProgress(videoName, 42, 180), false);
  assert.equal(database.record(await progressName()), undefined);
});

test("a place that the phone saved in the meantime is replaced when the page's is later", async () => {
  const { database, session } = await sessionOf([videoRecord()]);
  await session.saveProgress(videoName, 20, 180);
  database.remoteSave({ recordName: await progressName(), fields: { position: double(30), playedAt: timestamp(40_000) } });

  assert.equal(await session.saveProgress(videoName, 90, 180), true);
  assert.equal(database.record(await progressName()).fields.position.value, 90);
});

test("a place that the phone saved later than now is kept", async () => {
  const { database, session, library } = await sessionOf([videoRecord()]);
  await session.saveProgress(videoName, 20, 180);
  database.remoteSave({ recordName: await progressName(), fields: { position: double(30), playedAt: timestamp(60_000) } });

  assert.equal(await session.saveProgress(videoName, 90, 180), false);
  assert.equal(database.record(await progressName()).fields.position.value, 30);
  assert.equal(library.progress(videoName).position, 30);
});

test("a place that the phone made before the page read it is found and changed, not made twice", async () => {
  const { database, session } = await sessionOf([videoRecord()]);
  database.remoteSave({
    recordName: await progressName(),
    recordType: "VersePlaybackProgress",
    fields: { videoID: string(videoName), position: double(30), playedAt: timestamp(40_000) },
  });

  assert.equal(await session.saveProgress(videoName, 90, 180), true);
  assert.equal(database.record(await progressName()).fields.position.value, 90);
});

test("a place whose record was deleted in the meantime is made again", async () => {
  const { database, session } = await sessionOf([videoRecord()]);
  await session.saveProgress(videoName, 20, 180);
  database.remoteDelete(await progressName());

  assert.equal(await session.saveProgress(videoName, 90, 180), true);
  assert.equal(database.record(await progressName()).fields.position.value, 90);
});

test("the length of a video is filled in when it is missing, and left alone when it is there", async () => {
  const { database, session } = await sessionOf([videoRecord()]);
  await session.saveProgress(videoName, 20, 180.5);
  assert.deepEqual(database.record(videoName).fields.duration, double(180.5));
  assert.equal(database.record(videoName).fields.url.value, "https://www.youtube.com/watch?v=JKpsGXPqMd8");

  await session.saveProgress(videoName, 40, 181);
  assert.equal(database.record(videoName).fields.duration.value, 180.5);
});

test("a length that is not known is not written", async () => {
  const { database, session } = await sessionOf([videoRecord()]);
  await session.saveProgress(videoName, 20, 0);
  await session.saveProgress(videoName, 40, Number.NaN);

  assert.equal(database.record(videoName).fields.duration, undefined);
});

test("a bookmark is made with what the app stores, and the same cue removes it again", async () => {
  const { database, session, library } = await sessionOf([videoRecord()]);

  assert.equal(await session.toggleBookmark(videoName, cue), "added");
  const [bookmark] = library.bookmarks(videoName);
  assert.match(bookmark.id, /^[0-9A-F]{8}-[0-9A-F]{4}-4[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$/);
  assert.deepEqual(database.record(bookmark.id).fields, {
    startTime: double(10),
    endTime: double(14),
    text: string("It's a start"),
    createdAt: timestamp(50_000),
    videoID: string(videoName),
  });

  assert.equal(await session.toggleBookmark(videoName, cue), "removed");
  assert.equal(database.record(bookmark.id), undefined);
  assert.deepEqual(library.bookmarks(videoName), []);
});

test("a bookmark from the app is removed by the cue that holds its middle", async () => {
  const fromApp = {
    recordName: "0B0B0B0B-0000-4000-8000-000000000002",
    recordType: "VerseSubtitleBookmark",
    fields: {
      startTime: double(9),
      endTime: double(13),
      text: string("It's a start"),
      createdAt: timestamp(1_000),
      videoID: string(videoName),
    },
  };
  const { database, session } = await sessionOf([videoRecord(), fromApp]);

  assert.equal(await session.toggleBookmark(videoName, cue), "removed");
  assert.equal(database.record(fromApp.recordName), undefined);
});

test("a bookmark cannot be made when the page may not write", async () => {
  const { session } = await sessionOf([videoRecord()], { canWrite: false });

  await assert.rejects(session.toggleBookmark(videoName, cue), (error) => error.code === "READ_ONLY");
});

const transcriptFile = { cues: [{ id: 0, startTime: 1, endTime: 2, text: "it&#39;s" }] };
const found = { ok: true, json: async () => transcriptFile };

test("the subtitles are downloaded from the address in the record, with a file name filled in", async () => {
  const asked = [];
  const { session } = await sessionOf([videoRecord(), transcriptRecord("https://assets.example/${f}?sig=1")], {
    fetchAsset: async (url) => (asked.push(url), found),
  });

  const transcript = await session.loadTranscript(videoName);

  assert.deepEqual(asked, ["https://assets.example/transcript.json?sig=1"]);
  assert.equal(transcript.cues[0].text, "it's");
});

test("a video without subtitles has none", async () => {
  const { session } = await sessionOf([videoRecord()]);

  assert.equal(await session.loadTranscript(videoName), null);
});

test("an address that is too old is replaced by a new one from the record", async () => {
  const asked = [];
  const { database, session } = await sessionOf([videoRecord(), transcriptRecord("https://assets.example/old")], {
    fetchAsset: async (url) => (asked.push(url), url.endsWith("/new") ? found : { ok: false }),
  });
  // iCloud gives a new address each time the record is read; the record itself did not change.
  database.remoteSave(transcriptRecord("https://assets.example/new"));

  const transcript = await session.loadTranscript(videoName);

  assert.deepEqual(asked, ["https://assets.example/old", "https://assets.example/new"]);
  assert.equal(transcript.cues.length, 1);
});

test("subtitles that cannot be downloaded at all are an error", async () => {
  const { session } = await sessionOf([videoRecord(), transcriptRecord("https://assets.example/old")], {
    fetchAsset: async () => {
      throw new TypeError("Failed to fetch");
    },
  });

  await assert.rejects(session.loadTranscript(videoName), /could not be downloaded/);
});

test("an imported file has a new address with its file name, and a YouTube video has none", async () => {
  const imported = {
    recordName: "0C0C0C0C-0000-4000-8000-000000000003",
    recordType: "VerseVideo",
    fields: {
      videoID: string("local-1"),
      url: string(""),
      createdAt: timestamp(1_000),
      source: string("importedFile"),
      fileExtension: string("m4a"),
      original: { value: { downloadURL: "https://assets.example/${f}", size: 99 }, type: "ASSETID" },
    },
  };
  const { session } = await sessionOf([videoRecord(), imported]);

  assert.equal(await session.mediaURL(imported.recordName), "https://assets.example/original.m4a");
  assert.equal(await session.mediaURL(videoName), null);
});

// MARK: - What the page must not do to the library

test("nothing is saved for a video that the app deleted, whether the page heard of it or not", async () => {
  const { database, session } = await sessionOf([videoRecord()]);
  await session.saveProgress(videoName, 20, 180);

  // The app deletes a video together with its place.
  database.remoteDelete(videoName);
  database.remoteDelete(await progressName());
  assert.equal(await session.saveProgress(videoName, 90, 180), false);
  assert.equal(database.record(await progressName()), undefined);

  await session.refresh();
  assert.equal(await session.saveProgress(videoName, 95, 180), false);
  assert.equal(database.record(await progressName()), undefined);
});

test("the first save for a video asks iCloud whether the video is still there", async () => {
  const { database, session, library } = await sessionOf([videoRecord()]);
  database.remoteDelete(videoName);

  assert.equal(await session.saveProgress(videoName, 90, 180), false);
  assert.equal(database.record(await progressName()), undefined);
  assert.equal(library.video(videoName), null);
});

test("a bookmark is not made for a video that the app deleted", async () => {
  const { database, session, library } = await sessionOf([videoRecord()]);
  database.remoteDelete(videoName);

  assert.equal(await session.toggleBookmark(videoName, cue), "unchanged");
  assert.deepEqual(library.bookmarks(videoName), []);
});

test("two presses at once add the bookmark and take it away again, and never make two", async () => {
  const { session, library } = await sessionOf([videoRecord()]);

  const outcomes = await Promise.all([session.toggleBookmark(videoName, cue), session.toggleBookmark(videoName, cue)]);

  assert.deepEqual(outcomes, ["added", "removed"]);
  assert.deepEqual(library.bookmarks(videoName), []);
});

test("a change of a bookmark that fails does not hold up the next one", async () => {
  const { database, session } = await sessionOf([videoRecord()]);
  database.failNextRequest("SERVICE_UNAVAILABLE");

  await assert.rejects(session.toggleBookmark(videoName, cue), (error) => error.code === "SERVICE_UNAVAILABLE");
  assert.equal(await session.toggleBookmark(videoName, cue), "added");
});

test("a line without text is not bookmarked", async () => {
  const { session, library } = await sessionOf([videoRecord()]);

  await assert.rejects(session.toggleBookmark(videoName, { ...cue, text: "" }), TypeError);
  assert.deepEqual(library.bookmarks(videoName), []);
});

test("only a bookmark can be deleted", async () => {
  const { database, session } = await sessionOf([videoRecord()]);

  await assert.rejects(session.deleteBookmark(videoName), TypeError);
  assert.ok(database.record(videoName));
});

test("a length that the app's own change refused is read again, not tried with the old tag", async () => {
  const place = {
    recordName: await progressName(),
    recordType: "VersePlaybackProgress",
    fields: { videoID: string(videoName), position: double(10), playedAt: timestamp(40_000) },
  };
  const { database, session, library } = await sessionOf([videoRecord(), place]);
  database.remoteSave(videoRecord({ title: string("Renamed in the app") }));

  assert.equal(await session.saveProgress(videoName, 20, 180), true);
  assert.equal(library.video(videoName).title, "Renamed in the app");
  assert.equal(database.record(videoName).fields.duration, undefined);

  await session.saveProgress(videoName, 40, 180);
  assert.deepEqual(database.record(videoName).fields.duration, double(180));
});

test("an answer to a save that holds only the fields that were sent makes the page read the record again", async () => {
  const database = new FakeDatabase({ records: [videoRecord()] });
  // iCloud's answer to an update was not seen yet. This is the form that the page could not use as a record.
  const answersInPart = {
    fetchRecordZoneChanges: (options) => database.fetchRecordZoneChanges(options),
    fetchRecords: (names, options) => database.fetchRecords(names, options),
    newRecordsBatch(options) {
      const batch = database.newRecordsBatch(options);
      const commit = batch.commit;
      batch.commit = async () => {
        const answer = await commit();
        return { ...answer, records: answer.records.map((record) => ({ ...record, fields: { position: record.fields.position } })) };
      };
      return batch;
    },
  };
  const session = new LibrarySession({ zone: new LibraryZone(answersInPart, { canWrite: true }), library: new Library(), now: () => 50_000 });
  await session.refresh();

  await session.saveProgress(videoName, 20, 0);
  await session.saveProgress(videoName, 40, 0);

  assert.equal(session.library.progress(videoName).position, 40);
  assert.ok(session.library.video(videoName));
  assert.deepEqual(session.unreadableRecords, []);
});

test("a session that was closed drops what iCloud still answers and writes nothing more", async () => {
  const { database, session, library } = await sessionOf([videoRecord()]);
  database.remoteSave(videoRecord({ title: string("Arrived late") }));

  const late = session.refresh();
  session.close();
  await late;

  assert.equal(library.video(videoName).title, null);
  assert.equal(session.canWrite, false);
  assert.equal(await session.saveProgress(videoName, 90, 180), false);
  await assert.rejects(session.toggleBookmark(videoName, cue));
  assert.equal(database.record(await progressName()), undefined);
});

test("a bookmark that another change removed while this one waited is simply gone", async () => {
  const { session, library } = await sessionOf([videoRecord()]);
  await session.toggleBookmark(videoName, cue);
  const [bookmark] = library.bookmarks(videoName);

  const outcomes = await Promise.all([session.toggleBookmark(videoName, cue), session.deleteBookmark(bookmark.id), session.deleteBookmark(bookmark.id)]);

  assert.deepEqual(outcomes, ["removed", undefined, undefined]);
  assert.deepEqual(library.bookmarks(videoName), []);
});
