// The records of the app's library in iCloud, as `apps/ios/Verse/Library/Models` declares them.
// The app refuses a record that does not match and then stops keeping its place in the changes
// of iCloud, so the page writes nothing that this table does not allow.

export const containerIdentifier = "iCloud.app.muukii.verse";
export const zoneName = "VerseLibrary-v1";

/** A record that does not match the table. */
export class WireError extends Error {
  constructor(message, { recordName, recordType }) {
    super(message);
    this.name = "WireError";
    this.recordName = recordName;
    this.recordType = recordType;
  }
}

const required = true;

/**
 * One row for each field: the name in the page, the key in iCloud, its CloudKit type, and whether
 * the app needs it. A relationship is a string field that holds the record name of the other record.
 */
const table = {
  video: {
    recordType: "VerseVideo",
    fields: [
      ["videoID", "videoID", "STRING", required],
      ["url", "url", "STRING", required],
      ["title", "title", "STRING"],
      ["author", "author", "STRING"],
      ["thumbnailURL", "thumbnailURL", "STRING"],
      ["createdAt", "createdAt", "TIMESTAMP", required],
      ["source", "source", "STRING", required],
      ["mediaKind", "mediaKind", "STRING"],
      ["fileExtension", "fileExtension", "STRING"],
      ["sortOrder", "sortOrder", "STRING"],
      ["duration", "duration", "DOUBLE"],
    ],
    assets: [["original", "original"]],
  },
  transcript: {
    recordType: "VerseTranscript",
    fields: [
      ["videoRecordName", "videoID", "RELATIONSHIP", required],
      ["revision", "revision", "STRING", required],
      ["updatedAt", "updatedAt", "TIMESTAMP", required],
    ],
    assets: [["document", "document"]],
  },
  progress: {
    recordType: "VersePlaybackProgress",
    fields: [
      ["videoRecordName", "videoID", "RELATIONSHIP", required],
      ["position", "position", "DOUBLE"],
      ["playedAt", "playedAt", "TIMESTAMP", required],
    ],
    assets: [],
  },
  playlist: {
    recordType: "VersePlaylist",
    fields: [
      ["name", "name", "STRING", required],
      ["createdAt", "createdAt", "TIMESTAMP", required],
      ["updatedAt", "updatedAt", "TIMESTAMP", required],
    ],
    assets: [],
  },
  playlistEntry: {
    recordType: "VersePlaylistEntry",
    fields: [
      ["order", "order", "INT64", required],
      ["addedAt", "addedAt", "TIMESTAMP", required],
      ["playlistRecordName", "playlistID", "RELATIONSHIP", required],
      ["videoRecordName", "videoID", "RELATIONSHIP", required],
    ],
    assets: [],
  },
  bookmark: {
    recordType: "VerseSubtitleBookmark",
    fields: [
      ["startTime", "startTime", "DOUBLE", required],
      ["endTime", "endTime", "DOUBLE", required],
      ["text", "text", "STRING", required],
      ["createdAt", "createdAt", "TIMESTAMP", required],
      ["videoRecordName", "videoID", "RELATIONSHIP", required],
    ],
    assets: [],
  },
};

const typeOfRecordType = new Map(Object.entries(table).map(([type, { recordType }]) => [recordType, type]));

/** Whether a value can be stored in a field of this kind. */
const isValid = {
  STRING: (value) => typeof value === "string",
  RELATIONSHIP: (value) => typeof value === "string" && value !== "",
  DOUBLE: (value) => Number.isFinite(value),
  INT64: (value) => Number.isSafeInteger(value),
  TIMESTAMP: (value) => Number.isSafeInteger(value),
};

/** The type that iCloud is told. Without it, a whole number in a DOUBLE field is taken for an INT64. */
const wireType = { STRING: "STRING", RELATIONSHIP: "STRING", DOUBLE: "DOUBLE", INT64: "INT64", TIMESTAMP: "TIMESTAMP" };

export function recordTypeOf(type) {
  return table[type].recordType;
}

/**
 * A record from CloudKit JS as a plain object, or null for a record type that the page does not
 * show. Fields that are absent are null. Throws `WireError` for a record that the page cannot read.
 */
export function decodeRecord(record) {
  const type = typeOfRecordType.get(record.recordType);
  if (!type) return null;
  const fail = (message) => {
    throw new WireError(message, record);
  };

  const fields = record.fields ?? {};
  const model = { type, id: record.recordName, changeTag: record.recordChangeTag };
  for (const [name, key, kind, isRequired] of table[type].fields) {
    const value = fields[key]?.value;
    if (value === undefined || value === null) {
      if (isRequired) fail(`${record.recordType} has no "${key}".`);
      model[name] = null;
    } else {
      if (!isValid[kind](value)) fail(`"${key}" of ${record.recordType} is not a ${wireType[kind]}.`);
      model[name] = value;
    }
  }
  for (const [name, key] of table[type].assets) {
    const value = fields[key]?.value;
    model[name] = value?.downloadURL ? { downloadURL: value.downloadURL, size: value.size ?? null } : null;
  }
  return model;
}

/**
 * The `fields` of a save, for the given properties only, each with its type. Throws for a property
 * that the type does not have and for a value of the wrong kind.
 */
export function encodeFields(type, values) {
  const rows = new Map(table[type].fields.map((row) => [row[0], row]));
  const fields = {};
  for (const [name, value] of Object.entries(values)) {
    const row = rows.get(name);
    if (!row) throw new TypeError(`A ${type} has no "${name}" to save.`);
    const [, key, kind] = row;
    if (!isValid[kind](value)) throw new TypeError(`"${name}" of a ${type} cannot be ${JSON.stringify(value)}.`);
    // Stricter than the reading: the page shows a record with another name, but never writes one.
    if (kind === "RELATIONSHIP") requireRecordName(value);
    fields[key] = { value, type: wireType[kind] };
  }
  return fields;
}

/** The form of every record name in the library: a UUID in capitals, as Swift writes it. */
const recordNamePattern = /^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$/;

/**
 * Throws unless the app can read `recordName` as the name of a record. A record with another
 * name stops the app from keeping its place in the changes, and deleting it does not help.
 */
export function requireRecordName(recordName) {
  if (!recordNamePattern.test(recordName)) throw new TypeError(`${JSON.stringify(recordName)} is not the name of a record.`);
}

/** Throws unless `values` has everything that a new record of the type needs. */
export function requireComplete(type, values) {
  for (const [name, , , isRequired] of table[type].fields) {
    if (isRequired && !(name in values)) throw new TypeError(`A new ${type} needs "${name}".`);
  }
}
