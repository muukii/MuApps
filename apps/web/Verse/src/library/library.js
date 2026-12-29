/** Ascending, as Swift compares strings: by code unit, not by the reader's language. */
function compare(a, b) {
  return a < b ? -1 : a > b ? 1 : 0;
}

/** Whether a video has the words of a search in its title or its author, in any letter case. */
function matching(query) {
  const needle = query.trim().toLowerCase();
  return (video) => needle === "" || `${video.title ?? video.videoID}\n${video.author ?? ""}`.toLowerCase().includes(needle);
}

/**
 * The library in memory: the records that the page read, and the lists that the app shows.
 * It dispatches "change" after every `apply`.
 */
export class Library extends EventTarget {
  #models = new Map();

  /** Adds, replaces and removes records. `records` are models of `decodeRecord`. */
  apply({ records = [], deletedRecordNames = [] }) {
    for (const model of records) this.#models.set(model.id, model);
    for (const name of deletedRecordNames) this.#models.delete(name);
    this.dispatchEvent(new Event("change"));
  }

  clear() {
    this.#models.clear();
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
        const playedAt = (video) => this.progress(video.id)?.playedAt ?? null;
        return videos.sort((a, b) => {
          const [left, right] = [playedAt(a), playedAt(b)];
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

  /** The app keeps one record of progress for a video. */
  progress(videoRecordName) {
    return this.#of("progress", videoRecordName)[0] ?? null;
  }

  transcript(videoRecordName) {
    return this.#of("transcript", videoRecordName)[0] ?? null;
  }

  bookmarks(videoRecordName) {
    return this.#of("bookmark", videoRecordName).sort((a, b) => a.startTime - b.startTime || compare(a.id, b.id));
  }

  #all(type) {
    return [...this.#models.values()].filter((model) => model.type === type);
  }

  #of(type, videoRecordName) {
    return this.#all(type).filter((model) => model.videoRecordName === videoRecordName);
  }

  #one(type, id) {
    const model = this.#models.get(id);
    return model?.type === type ? model : null;
  }
}
