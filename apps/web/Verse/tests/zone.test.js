import assert from "node:assert/strict";
import { test } from "node:test";
import { FakeDatabase } from "../src/cloud/fake-database.js";
import { LibraryZone, ZoneError } from "../src/cloud/zone.js";

const playlist = (recordName, name) => ({
  recordName,
  recordType: "VersePlaylist",
  fields: { name: { value: name, type: "STRING" } },
});

const names = (records) => records.map((record) => record.recordName).sort();

test("the first fetch gives the whole zone and the next one only what changed", async () => {
  const database = new FakeDatabase({ records: [playlist("A", "One"), playlist("B", "Two")] });
  const zone = new LibraryZone(database);

  const first = await zone.fetchChanges();
  assert.deepEqual(names(first.records), ["A", "B"]);
  assert.deepEqual(first.deletedRecordNames, []);
  assert.equal(first.isMissing, false);

  assert.deepEqual((await zone.fetchChanges()).records, []);

  database.remoteSave(playlist("B", "Two again"));
  database.remoteDelete("A");
  const next = await zone.fetchChanges();
  assert.deepEqual(names(next.records), ["B"]);
  assert.equal(next.records[0].fields.name.value, "Two again");
  assert.deepEqual(next.deletedRecordNames, ["A"]);
});

test("a fetch follows the pages until nothing more is coming", async () => {
  const records = Array.from({ length: 7 }, (_, index) => playlist(`P${index}`, `Playlist ${index}`));
  const zone = new LibraryZone(new FakeDatabase({ records, pageSize: 3 }));

  assert.equal((await zone.fetchChanges()).records.length, 7);
});

test("a record that changed and then went away is reported once, as deleted", async () => {
  const database = new FakeDatabase({ records: [playlist("A", "One")], pageSize: 1 });
  const zone = new LibraryZone(database);
  await zone.fetchChanges();

  database.remoteSave(playlist("B", "Two"));
  database.remoteDelete("B");
  const { records, deletedRecordNames } = await zone.fetchChanges();
  assert.deepEqual(records, []);
  assert.deepEqual(deletedRecordNames, ["B"]);
});

test("a zone that is not there yet is reported as missing, not as a failure", async () => {
  const zone = new LibraryZone(new FakeDatabase({ hasZone: false }));

  assert.deepEqual(await zone.fetchChanges(), { records: [], deletedRecordNames: [], isMissing: true });
});

test("after a reset the next fetch gives the whole zone again", async () => {
  const zone = new LibraryZone(new FakeDatabase({ records: [playlist("A", "One")] }));
  await zone.fetchChanges();

  zone.reset();
  assert.equal((await zone.fetchChanges()).records.length, 1);
});

test("a fetch that fails keeps its place, so nothing is lost", async () => {
  const database = new FakeDatabase({ records: [playlist("A", "One")] });
  const zone = new LibraryZone(database);

  database.failNextRequest("AUTHENTICATION_REQUIRED");
  await assert.rejects(zone.fetchChanges(), (error) => error instanceof ZoneError && error.code === "AUTHENTICATION_REQUIRED");
  assert.equal((await zone.fetchChanges()).records.length, 1);
});

test("a lookup gives the record, or null when there is none", async () => {
  const zone = new LibraryZone(new FakeDatabase({ records: [playlist("A", "One")] }));

  assert.equal((await zone.lookup("A")).fields.name.value, "One");
  assert.equal(await zone.lookup("B"), null);
});

test("a zone that cannot write sends nothing", async () => {
  const database = new FakeDatabase({ records: [playlist("A", "One")] });
  const zone = new LibraryZone(database);
  const isReadOnly = (error) => error instanceof ZoneError && error.code === "READ_ONLY";

  await assert.rejects(zone.create(playlist("B", "Two")), isReadOnly);
  await assert.rejects(zone.update({ ...playlist("A", "Changed"), recordChangeTag: database.record("A").recordChangeTag }), isReadOnly);
  await assert.rejects(zone.delete("A"), isReadOnly);
  assert.equal(database.record("A").fields.name.value, "One");
  assert.equal(database.record("B"), undefined);
});

test("a create saves a new record and refuses a name that is taken", async () => {
  const database = new FakeDatabase();
  const zone = new LibraryZone(database, { canWrite: true });

  const saved = await zone.create(playlist("A", "One"));
  assert.equal(saved.recordName, "A");
  assert.ok(saved.recordChangeTag);

  await assert.rejects(zone.create(playlist("A", "Other")), (error) => error.code === "CONFLICT");
  assert.equal(database.record("A").fields.name.value, "One");
});

test("an update changes only the fields that it sends", async () => {
  const database = new FakeDatabase({
    records: [
      {
        recordName: "T",
        recordType: "VerseTranscript",
        fields: {
          revision: { value: "1", type: "STRING" },
          document: { value: { downloadURL: "https://example.com/t", size: 10 }, type: "ASSETID" },
        },
      },
    ],
  });
  const zone = new LibraryZone(database, { canWrite: true });
  const { recordChangeTag } = database.record("T");

  const saved = await zone.update({
    recordName: "T",
    recordType: "VerseTranscript",
    recordChangeTag,
    fields: { revision: { value: "2", type: "STRING" } },
  });

  assert.equal(saved.fields.revision.value, "2");
  assert.equal(saved.fields.document.value.size, 10);
  assert.notEqual(saved.recordChangeTag, recordChangeTag);
});

test("an update with an old tag is a conflict and changes nothing", async () => {
  const database = new FakeDatabase({ records: [playlist("A", "One")] });
  const zone = new LibraryZone(database, { canWrite: true });
  const { recordChangeTag } = database.record("A");
  database.remoteSave(playlist("A", "From the phone"));

  await assert.rejects(zone.update({ ...playlist("A", "From the web"), recordChangeTag }), (error) => error.code === "CONFLICT");
  assert.equal(database.record("A").fields.name.value, "From the phone");
});

test("a delete removes the record, and a record that is gone already is fine", async () => {
  const database = new FakeDatabase({ records: [playlist("A", "One")] });
  const zone = new LibraryZone(database, { canWrite: true });

  await zone.delete("A");
  assert.equal(database.record("A"), undefined);
  await zone.delete("A");
});

test("a zone that iCloud reports as missing by refusing the request counts as missing too", async () => {
  const database = new FakeDatabase({ records: [playlist("A", "One")] });
  const zone = new LibraryZone(database);
  database.failNextRequest("ZONE_NOT_FOUND");

  assert.deepEqual(await zone.fetchChanges(), { records: [], deletedRecordNames: [], isMissing: true });
});
