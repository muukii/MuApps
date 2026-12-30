import { zoneName } from "../library/schema.js";

const zoneID = { zoneName };

/**
 * A request that iCloud refused. `code` is the server's code, such as "CONFLICT" or
 * "AUTHENTICATION_REQUIRED", or "READ_ONLY" for a write that the page did not send.
 */
export class ZoneError extends Error {
  constructor(code, message) {
    super(message ?? code);
    this.name = "ZoneError";
    this.code = code;
  }
}

/** iCloud has two codes for a record that is not what the save expected. The page treats them as one. */
function codeOf(error) {
  const code = error?.serverErrorCode ?? error?.ckErrorCode ?? "UNKNOWN_ERROR";
  return code === "EXISTS" ? "CONFLICT" : code;
}

function zoneError(error) {
  return new ZoneError(codeOf(error), error?.reason ?? error?.message);
}

/**
 * The zone that holds the library, through the private database of CloudKit JS.
 *
 * CloudKit JS rejects when the whole request fails, and resolves with `hasErrors` when a single
 * record or zone fails. Both become a `ZoneError` here.
 *
 * A save names what it does: `create` or `update`. An update changes only the fields that it
 * sends. The page never replaces a record, because that would take away the fields it does not
 * know, such as the file of a transcript.
 */
export class LibraryZone {
  #database;
  #canWrite;
  #syncToken;

  constructor(database, { canWrite = false } = {}) {
    this.#database = database;
    this.#canWrite = canWrite;
  }

  get canWrite() {
    return this.#canWrite;
  }

  /**
   * What changed since the last call, as records and as the names of deleted records. The first
   * call gives the whole zone. `isMissing` says that the zone is not there yet: the app makes it
   * when it first syncs.
   */
  async fetchChanges() {
    // By name, so that a record that changed and then went away counts once, as gone.
    const changes = new Map();
    let syncToken = this.#syncToken;
    for (;;) {
      const response = await this.#changesSince(syncToken);
      if (!response) return { records: [], deletedRecordNames: [], isMissing: true };
      const zone = response.zones[0];
      for (const record of zone.records ?? []) changes.set(record.recordName, record.deleted ? null : record);
      syncToken = zone.syncToken;
      if (!zone.moreComing) break;
    }
    // Kept only now: a fetch that fails halfway starts again from the old place.
    this.#syncToken = syncToken;

    const records = [...changes.values()].filter(Boolean);
    const deletedRecordNames = [...changes].flatMap(([name, record]) => (record ? [] : [name]));
    return { records, deletedRecordNames, isMissing: false };
  }

  /** One answer of the changes, or null when the zone is not there. */
  async #changesSince(syncToken) {
    try {
      const response = await this.#ask(() => this.#database.fetchRecordZoneChanges({ zoneID, syncToken }));
      if (response.hasErrors) throw zoneError(response.errors[0]);
      return response;
    } catch (error) {
      // iCloud can say this for the zone alone or by refusing the whole request.
      if (error.code === "ZONE_NOT_FOUND") return null;
      throw error;
    }
  }

  /** Forgets the place in the changes, so that the next fetch gives the whole zone. */
  reset() {
    this.#syncToken = undefined;
  }

  /** The record as it is now, or null when there is none. */
  async lookup(recordName) {
    const response = await this.#ask(() => this.#database.fetchRecords([recordName], { zoneID }));
    if (response.hasErrors) {
      if (codeOf(response.errors[0]) === "NOT_FOUND") return null;
      throw zoneError(response.errors[0]);
    }
    return response.records[0] ?? null;
  }

  /** Saves a new record. A record of that name that exists already is a "CONFLICT". */
  async create({ recordName, recordType, fields }) {
    return this.#save((batch) => batch.create({ recordName, recordType, fields }));
  }

  /** Changes the given fields of a record. A tag that is no longer the newest is a "CONFLICT". */
  async update({ recordName, recordType, recordChangeTag, fields }) {
    return this.#save((batch) => batch.update({ recordName, recordType, recordChangeTag, fields }));
  }

  /** Deletes a record. One that is gone already is fine. */
  async delete(recordName) {
    try {
      await this.#save((batch) => batch.forceDelete({ recordName }));
    } catch (error) {
      if (error.code !== "NOT_FOUND") throw error;
    }
  }

  async #save(operation) {
    if (!this.#canWrite) throw new ZoneError("READ_ONLY", "The page does not change the library.");
    const response = await this.#ask(() => operation(this.#database.newRecordsBatch({ zoneID })).commit());
    if (response.hasErrors) throw zoneError(response.errors[0]);
    return response.records[0] ?? null;
  }

  async #ask(request) {
    try {
      return await request();
    } catch (error) {
      throw zoneError(error);
    }
  }
}
