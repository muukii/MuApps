// A port of `VerseRecordIdentity.swift`.

/** Changing this would give the same content a second record. */
const namespace = "app.muukii.verse.v1:";

/**
 * The name the app gives to a record that it can name from its content, so that two devices
 * that add the same thing make one record. The app writes the UUID in capitals; a name in
 * small letters would be another record.
 */
export async function recordIdentity(key) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(namespace + key));
  const bytes = new Uint8Array(digest, 0, 16);
  bytes[6] = (bytes[6] & 0x0f) | 0x80;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  const hex = Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("").toUpperCase();
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join("-");
}

/** What each kind of record is named from. The record names inside a key are in capitals. */
export const identityKey = {
  youtubeVideo: (youtubeID) => `youtube:${youtubeID}`,
  progress: (videoRecordName) => `progress:${videoRecordName}`,
  transcript: (videoRecordName) => `transcript:${videoRecordName}`,
  playlistEntry: (playlistRecordName, videoRecordName) => `entry:${playlistRecordName}:${videoRecordName}`,
};

/** A name for a record that has nothing to be named from, such as a bookmark. */
export function randomRecordName() {
  return crypto.randomUUID().toUpperCase();
}
