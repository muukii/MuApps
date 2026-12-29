import { identityKey, randomRecordName, recordIdentity } from "./identity.js";
import { WireError, decodeRecord, encodeFields, recordTypeOf, requireComplete, requireRecordName } from "./schema.js";
import { bookmarkMatchesCue, parseTranscript } from "./subtitle.js";

/** The app writes nothing for a video that was only opened. `VerseContentStore` has the same limit. */
const minimumPosition = 5;

/** iCloud leaves the name of the file open in the address of a download. */
function downloadAddress(asset, fileName) {
  return asset.downloadURL.replace("${f}", encodeURIComponent(fileName));
}

/**
 * The library as the page uses it: what is in iCloud, kept up to date in a `Library`, and the two
 * changes that the page makes, the place in a video and the bookmarks.
 *
 * Every write goes through `encodeFields`, because a record that the app cannot read stops it
 * from keeping its place in the changes of iCloud.
 */
export class LibrarySession {
  #zone;
  #library;
  #fetchAsset;
  #now;
  #unreadable = new Map();
  #isZoneMissing = false;
  #refreshing = null;
  #isClosed = false;
  /** The last change of a bookmark. The next one waits for it, so that each sees what the one before did. */
  #bookmarkTurn = Promise.resolve();

  constructor({ zone, library, fetchAsset = (url) => fetch(url), now = () => Date.now() }) {
    this.#zone = zone;
    this.#library = library;
    this.#fetchAsset = fetchAsset;
    this.#now = now;
  }

  get library() {
    return this.#library;
  }

  get canWrite() {
    return this.#zone.canWrite && !this.#isClosed;
  }

  /**
   * Ends the session, when another library takes its place. Answers of iCloud that are still on
   * their way are dropped, and nothing more is written.
   */
  close() {
    this.#isClosed = true;
  }

  /** Records that the page could not read, as `{ recordName, recordType, reason }`. They are left as they are. */
  get unreadableRecords() {
    return [...this.#unreadable.values()];
  }

  /** Whether the library is not in iCloud yet: the app makes it at its first sync. */
  get isZoneMissing() {
    return this.#isZoneMissing;
  }

  /** Reads what changed in iCloud. Calls that overlap share one request. */
  refresh() {
    this.#refreshing ??= this.#fetch().finally(() => {
      this.#refreshing = null;
    });
    return this.#refreshing;
  }

  /**
   * Saves the place in a video. Gives whether it wrote: not under five seconds, and not over a
   * place that another device saved later.
   */
  async saveProgress(videoRecordName, position, duration) {
    if (!this.canWrite || !(position > minimumPosition)) return false;
    // A video that the app deleted gets no new records: nothing would ever remove them.
    if (!this.#library.video(videoRecordName)) return false;

    const values = { position, playedAt: this.#now() };
    const didSave = await this.#saveProgress(videoRecordName, values);
    if (didSave) await this.#fillInDuration(videoRecordName, duration);
    return didSave;
  }

  /**
   * Bookmarks the cue, or removes the bookmark that it has. Gives "added" or "removed", or
   * "unchanged" for a video that is no longer in the library.
   */
  toggleBookmark(videoRecordName, cue) {
    return this.#inBookmarkTurn(async () => {
      const existing = this.#library.bookmarks(videoRecordName).find((bookmark) => bookmarkMatchesCue(bookmark, cue));
      if (existing) {
        await this.#deleteBookmark(existing.id);
        return "removed";
      }
      // The app needs the text of a bookmark, and iCloud may not keep an empty one.
      if (cue.text === "") throw new TypeError("A line without text cannot be bookmarked.");
      if (!(await this.#hasVideo(videoRecordName))) return "unchanged";
      await this.#create("bookmark", randomRecordName(), {
        startTime: cue.startTime,
        endTime: cue.endTime,
        text: cue.text,
        createdAt: this.#now(),
        videoRecordName,
      });
      return "added";
    });
  }

  deleteBookmark(bookmarkID) {
    // The delete does not ask what the record is, so the page does: a wrong name must never
    // take a video and its file away.
    if (!this.#library.bookmark(bookmarkID)) return Promise.reject(new TypeError("There is no such bookmark."));
    return this.#inBookmarkTurn(() => this.#deleteBookmark(bookmarkID));
  }

  /** The subtitles of a video, or null when it has none. */
  async loadTranscript(videoRecordName) {
    const document = () => this.#library.transcript(videoRecordName)?.document ?? null;
    if (!document()) return null;

    let response = await this.#download(document(), "transcript.json");
    if (!response) {
      // The address of a download is good for about an hour. A new one comes with the record.
      await this.#lookup(this.#library.transcript(videoRecordName).id);
      if (!document()) return null;
      response = await this.#download(document(), "transcript.json");
    }
    if (!response) throw new Error("The subtitles could not be downloaded.");
    return parseTranscript(await response.json());
  }

  /** A new address of the file of an imported video, or null when it has none in iCloud. */
  async mediaURL(videoRecordName) {
    await this.#lookup(videoRecordName);
    const video = this.#library.video(videoRecordName);
    return video?.original ? downloadAddress(video.original, `original.${video.fileExtension ?? "media"}`) : null;
  }

  // MARK: - Reading

  async #fetch() {
    const { records, deletedRecordNames, isMissing } = await this.#zone.fetchChanges();
    this.#isZoneMissing = isMissing;
    this.#apply(records, deletedRecordNames);
  }

  async #lookup(recordName) {
    const record = await this.#zone.lookup(recordName);
    this.#apply(record ? [record] : [], record ? [] : [recordName]);
  }

  async #download(asset, fileName) {
    try {
      const response = await this.#fetchAsset(downloadAddress(asset, fileName));
      return response.ok ? response : null;
    } catch {
      return null;
    }
  }

  /** Asks iCloud whether the video is still there. The page may not have heard yet that the app deleted it. */
  async #hasVideo(videoRecordName) {
    if (!this.#library.video(videoRecordName)) return false;
    await this.#lookup(videoRecordName);
    return this.#library.video(videoRecordName) !== null;
  }

  /** Takes records as iCloud gives them. One that cannot be read is set aside, and the rest still counts. */
  #apply(records, deletedRecordNames) {
    if (this.#isClosed) return;
    const models = [];
    const gone = [...deletedRecordNames];
    for (const name of deletedRecordNames) this.#unreadable.delete(name);

    for (const record of records) {
      try {
        const model = decodeRecord(record);
        this.#unreadable.delete(record.recordName);
        if (model) models.push(model);
      } catch (error) {
        if (!(error instanceof WireError)) throw error;
        const { recordName, recordType } = record;
        this.#unreadable.set(recordName, { recordName, recordType, reason: error.message });
        // What the page showed for it before is no longer true.
        gone.push(recordName);
      }
    }
    this.#library.apply({ records: models, deletedRecordNames: gone });
  }

  // MARK: - Writing

  async #create(type, recordName, values) {
    requireRecordName(recordName);
    requireComplete(type, values);
    const fields = encodeFields(type, values);
    this.#requireOpen();
    await this.#applySaved(recordName, await this.#zone.create({ recordName, recordType: recordTypeOf(type), fields }));
  }

  async #update(model, values) {
    const fields = encodeFields(model.type, values);
    this.#requireOpen();
    const saved = await this.#zone.update({
      recordName: model.id,
      recordType: recordTypeOf(model.type),
      recordChangeTag: model.changeTag,
      fields,
    });
    await this.#applySaved(model.id, saved);
  }

  /**
   * Takes the answer to a save. It was not tried yet whether iCloud answers an update with the
   * whole record or only with the fields that were sent; a part is no record, so the record is
   * read again then.
   */
  async #applySaved(recordName, saved) {
    try {
      if (saved) decodeRecord(saved);
    } catch (error) {
      if (!(error instanceof WireError)) throw error;
      saved = null;
    }
    if (saved) this.#apply([saved], []);
    else await this.#lookup(recordName);
  }

  async #deleteBookmark(bookmarkID) {
    // The change before this one may have removed it already. Only a bookmark is ever sent.
    if (!this.#library.bookmark(bookmarkID)) return;
    this.#requireOpen();
    await this.#zone.delete(bookmarkID);
    this.#apply([], [bookmarkID]);
  }

  #inBookmarkTurn(change) {
    const turn = this.#bookmarkTurn.then(change);
    this.#bookmarkTurn = turn.catch(() => {});
    return turn;
  }

  #requireOpen() {
    if (this.#isClosed) throw new Error("This library is no longer shown.");
  }

  async #saveProgress(videoRecordName, values) {
    // The same name that the app gives it, so that a video keeps one record on every device.
    const recordName = await recordIdentity(identityKey.progress(videoRecordName));

    for (const isLastTry of [false, true]) {
      const existing = this.#library.progress(videoRecordName);
      try {
        if (existing) {
          await this.#update(existing, values);
        } else {
          // The first save for a video. Without the video, the app would never remove the record.
          if (!(await this.#hasVideo(videoRecordName))) return false;
          await this.#create("progress", recordName, { ...values, videoRecordName });
        }
        return true;
      } catch (error) {
        // Another device changed the record, or removed it, after the page last read it.
        const isStale = error.code === "CONFLICT" || error.code === "NOT_FOUND";
        if (!isStale || isLastTry) throw error;
        await this.#lookup(existing?.id ?? recordName);
        if (this.#library.progress(videoRecordName)?.playedAt > values.playedAt) return false;
      }
    }
    return false;
  }

  /**
   * The list shows how far a video was played only when the video has a length. The app sets it;
   * the page only fills it in when it is missing, so that two devices never take turns to change it.
   */
  async #fillInDuration(videoRecordName, duration) {
    const video = this.#library.video(videoRecordName);
    if (!video || video.duration > 0 || !(Number.isFinite(duration) && duration > 0)) return;
    try {
      await this.#update(video, { duration });
    } catch (error) {
      if (error.code !== "CONFLICT") throw error;
      // The app changed the video, and it will set the length. Reading the video again keeps
      // the next save from trying with the old tag.
      await this.#lookup(videoRecordName);
    }
  }
}
