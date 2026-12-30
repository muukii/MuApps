/**
 * A database in memory that answers as the private database of CloudKit JS answers, for the part
 * that `LibraryZone` uses. The sample library and the tests run on it.
 *
 * It keeps what the real one keeps: every save gives the record a new change tag, and the
 * changes of the zone are read from a place that the caller holds as a sync token.
 */
export class FakeDatabase {
  #records = new Map();
  #deletions = new Map();
  #version = 0;
  #hasZone;
  #pageSize;
  #failure = null;

  /** `records` are `{ recordName, recordType, fields }`. */
  constructor({ records = [], hasZone = true, pageSize = 200 } = {}) {
    this.#hasZone = hasZone;
    this.#pageSize = pageSize;
    for (const record of records) this.remoteSave(record);
  }

  // MARK: - What CloudKit JS has

  async fetchRecordZoneChanges({ zoneID, syncToken }) {
    this.#failIfAsked();
    if (!this.#hasZone) return result("zones", [], [failure("ZONE_NOT_FOUND", "Zone does not exist", { zoneID })]);

    const from = syncToken === undefined ? 0 : Number(syncToken);
    const changes = [
      ...[...this.#records.values()].map((record) => ({ version: record.version, record: publicRecord(record) })),
      ...[...this.#deletions].map(([recordName, version]) => ({ version, record: { recordName, deleted: true } })),
    ]
      .filter((change) => change.version > from)
      .sort((a, b) => a.version - b.version);
    const page = changes.slice(0, this.#pageSize);

    const zone = {
      zoneID,
      syncToken: String(page.at(-1)?.version ?? from),
      moreComing: changes.length > page.length,
      records: page.map((change) => change.record),
    };
    return result("zones", [zone]);
  }

  async fetchRecords(recordNames, _options) {
    this.#failIfAsked();
    const found = [];
    const errors = [];
    for (const recordName of recordNames) {
      const record = this.#records.get(recordName);
      if (record) found.push(publicRecord(record));
      else errors.push(failure("NOT_FOUND", "Record not found", { recordName }));
    }
    return result("records", found, errors);
  }

  newRecordsBatch(_options) {
    const operations = [];
    const batch = {
      create: (record) => (operations.push(() => this.#create(record)), batch),
      update: (record) => (operations.push(() => this.#update(record)), batch),
      forceDelete: (record) => (operations.push(() => this.#delete(record.recordName)), batch),
      commit: async () => {
        this.#failIfAsked();
        const saved = [];
        const errors = [];
        for (const operation of operations) {
          const outcome = operation();
          (outcome.serverErrorCode ? errors : saved).push(outcome);
        }
        return result("records", saved, errors);
      },
    };
    return batch;
  }

  // MARK: - For the tests and the sample library

  /** Changes a record as another device would: the given fields, a new tag, a new place in the changes. */
  remoteSave({ recordName, recordType, fields }) {
    const existing = this.#records.get(recordName);
    return publicRecord(this.#store(recordName, recordType ?? existing.recordType, { ...existing?.fields, ...fields }, existing));
  }

  remoteDelete(recordName) {
    this.#delete(recordName);
  }

  /** The record as it is stored, or undefined. */
  record(recordName) {
    const record = this.#records.get(recordName);
    return record && publicRecord(record);
  }

  /** Makes the next request fail whole, as a request without a session does. */
  failNextRequest(serverErrorCode) {
    this.#failure = failure(serverErrorCode, serverErrorCode);
  }

  // MARK: - The store

  #create({ recordName, recordType, fields }) {
    if (this.#records.has(recordName)) return failure("CONFLICT", "record to insert already exists", { recordName });
    return publicRecord(this.#store(recordName, recordType, fields));
  }

  #update({ recordName, recordChangeTag, fields }) {
    const existing = this.#records.get(recordName);
    if (!existing) return failure("NOT_FOUND", "Record not found", { recordName });
    if (existing.recordChangeTag !== recordChangeTag) return failure("CONFLICT", "The change tag is not the newest", { recordName });
    return publicRecord(this.#store(recordName, existing.recordType, { ...existing.fields, ...fields }, existing));
  }

  #delete(recordName) {
    if (!this.#records.delete(recordName)) return failure("NOT_FOUND", "Record not found", { recordName });
    this.#deletions.set(recordName, ++this.#version);
    return { recordName, deleted: true };
  }

  #store(recordName, recordType, fields, existing) {
    const version = ++this.#version;
    const timestamp = Date.now();
    const record = {
      recordName,
      recordType,
      recordChangeTag: version.toString(36),
      fields: structuredClone(fields),
      created: existing?.created ?? { timestamp },
      modified: { timestamp },
      version,
    };
    this.#records.set(recordName, record);
    this.#deletions.delete(recordName);
    return record;
  }

  #failIfAsked() {
    const error = this.#failure;
    this.#failure = null;
    if (error) throw error;
  }
}

/** A copy without the bookkeeping, so that the caller cannot change the store. */
function publicRecord({ version, ...record }) {
  return structuredClone(record);
}

/** The shape of a CloudKit JS response: what worked under `key`, what failed under `errors`. */
function result(key, items, errors = []) {
  return { [key]: items, errors, hasErrors: errors.length > 0 };
}

function failure(serverErrorCode, reason, where = {}) {
  return { ckErrorCode: serverErrorCode, serverErrorCode, reason, ...where };
}
