/** Ascending, as Swift compares strings: by code unit, not by the reader's language. */
function compare(a, b) {
  return a < b ? -1 : a > b ? 1 : 0;
}

/** Whether a video has the words of a search in its title or its author, in any letter case. */
function matching(query) {
  const needle = query.trim().toLowerCase();
  return (video) => needle === "" || `${video.title ?? video.videoID}\n${video.author ?? ""}`.toLowerCase().includes(needle);
}

/** The kinds of record that belong to one video. */
const videoParts = ["progress", "transcript", "bookmark"];

function partsKey(type, videoRecordName) {
  return `${type}\n${videoRecordName}`;
}

/**
 * The library in memory: the records that the page read, and the lists that the app shows.
 * It dispatches "change" after an `apply` that changed something.
 */
export class Library extends EventTarget {
  #models = new Map();
  /** The parts of each video by kind and video, so that a long list does not search every record for every row. */
  #parts = new Map();

  /** Adds, replaces and removes records. `records` are models of `decodeRecord`. */
  apply({ records = [], deletedRecordNames = [] }) {
    let hasChanged = false;
    for (const model of records) {
      this.#remove(model.id);
      this.#models.set(model.id, model);
      if (videoParts.includes(model.type)) this.#partsOf(model.type, model.videoRecordName).set(model.id, model);
      hasChanged = true;
    }
    for (const name of deletedRecordNames) hasChanged = this.#remove(name) || hasChanged;
    if (hasChanged) this.dispatchEvent(new Event("change"));
  }

  clear() {
    this.#models.clear();
    this.#parts.clear();
    this.dispatchEvent(new Event("change"));
  }

  get isEmpty() {
    return this.#models.size === 0;
  }

  video(id) {
    return this.#one("video", id);
  }

  /** `sort` is "manual", "lastPlayed" or "dateAdded". `query` is looked for in the title and the author. */
  videos({ sort = "manual", query = "" } = {}) {
    const videos = this.#all("video").filter(matching(query));
    const byNewest = (a, b) => b.createdAt - a.createdAt || compare(a.id, b.id);

    switch (sort) {
      case "manual":
        // An item gets its place when the app first shows it; until then it waits at the end.
        return videos.sort((a, b) => {
          if (a.sortOrder === null || b.sortOrder === null) return (a.sortOrder === null) - (b.sortOrder === null) || byNewest(a, b);
          return compare(a.sortOrder, b.sortOrder) || compare(a.id, b.id);
        });
      case "lastPlayed": {
        const playedAt = new Map(videos.map((video) => [video.id, this.progress(video.id)?.playedAt ?? null]));
        return videos.sort((a, b) => {
          const [left, right] = [playedAt.get(a.id), playedAt.get(b.id)];
          if (left === null || right === null) return (left === null) - (right === null) || byNewest(a, b);
          return right - left || byNewest(a, b);
        });
      }
      case "dateAdded":
        return videos.sort(byNewest);
      default:
        throw new TypeError(`There is no sort "${sort}".`);
    }
  }

  playlists() {
    return this.#all("playlist").sort((a, b) => b.updatedAt - a.updatedAt || compare(a.id, b.id));
  }

  playlist(id) {
    return this.#one("playlist", id);
  }

  /** The videos of a playlist in its order. An entry whose video is not here yet is left out. */
  playlistVideos(playlistID, { query = "" } = {}) {
    return this.#all("playlistEntry")
      .filter((entry) => entry.playlistRecordName === playlistID)
      .sort((a, b) => a.order - b.order || compare(a.id, b.id))
      .flatMap((entry) => this.video(entry.videoRecordName) ?? [])
      .filter(matching(query));
  }

  /** The app keeps one record of progress for a video. Should there be more, the newest one counts. */
  progress(videoRecordName) {
    return this.#newest("progress", videoRecordName, "playedAt");
  }

  transcript(videoRecordName) {
    return this.#newest("transcript", videoRecordName, "updatedAt");
  }

  bookmarks(videoRecordName) {
    return this.#of("bookmark", videoRecordName).sort((a, b) => a.startTime - b.startTime || compare(a.id, b.id));
  }

  bookmark(id) {
    return this.#one("bookmark", id);
  }

  #newest(type, videoRecordName, time) {
    return this.#of(type, videoRecordName).sort((a, b) => b[time] - a[time] || compare(a.id, b.id))[0] ?? null;
  }

  #all(type) {
    return [...this.#models.values()].filter((model) => model.type === type);
  }

  #of(type, videoRecordName) {
    return [...(this.#parts.get(partsKey(type, videoRecordName))?.values() ?? [])];
  }

  #partsOf(type, videoRecordName) {
    const key = partsKey(type, videoRecordName);
    if (!this.#parts.has(key)) this.#parts.set(key, new Map());
    return this.#parts.get(key);
  }

  /** Takes a record out. Gives whether it was there. */
  #remove(id) {
    const model = this.#models.get(id);
    if (!model) return false;
    this.#models.delete(id);
    if (videoParts.includes(model.type)) {
      const parts = this.#partsOf(model.type, model.videoRecordName);
      parts.delete(id);
      if (parts.size === 0) this.#parts.delete(partsKey(model.type, model.videoRecordName));
    }
    return true;
  }

  #one(type, id) {
    const model = this.#models.get(id);
    return model?.type === type ? model : null;
  }
}
