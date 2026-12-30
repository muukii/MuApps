import { icons, placeButton } from "../controls/button.js";
import { bookmarkMatchesCue, formatTime, matchingCueIndexes, playedWordCount } from "../library/subtitle.js";

const el = (tag, className, ...children) => {
  const node = document.createElement(tag);
  if (className) node.className = className;
  node.append(...children.filter(Boolean));
  return node;
};

/** Keys that move a list. After one of them the list stays where the reader put it. */
const scrollKeys = ["ArrowUp", "ArrowDown", "PageUp", "PageDown", "Home", "End"];

/**
 * The subtitles of a video as a list of lines, and its bookmarks. The line that is spoken is
 * marked and kept in the middle, until the reader scrolls away.
 */
export class TranscriptView {
  #onSeek;
  #onRemoveBookmark;

  /** "waiting", "ready", "none" or "failed". */
  #state = "waiting";
  #mode = "lines";
  #cues = [];
  #rows = [];
  #bookmarks = [];
  #canWrite = false;
  #currentIndex = -1;
  #playedWords = -1;
  #isFollowing = true;
  #matches = [];
  #matchAt = 0;

  #lines = document.querySelector("#lines");
  #bookmarkList = document.querySelector("#bookmarks");
  #empty = document.querySelector("#read-empty");
  #matchCount = document.querySelector("#match-count");
  #modeControl;
  #search;
  #follow;

  /** `onSeek` gets a time in seconds, `onRemoveBookmark` the name of a bookmark. */
  constructor({ onSeek, onRemoveBookmark }) {
    this.#onSeek = onSeek;
    this.#onRemoveBookmark = onRemoveBookmark;

    this.#modeControl = SegmentedControl.create({
      ...Semantics.choice("view", "row"),
      options: [
        ["Subtitles", "lines"],
        ["Bookmarks", "bookmarks"],
      ],
      label: "Show",
      onChange: (mode) => {
        this.#mode = mode;
        this.#drawMode();
      },
    });
    document.querySelector("#read-mode").replaceWith(this.#modeControl.element);

    this.#search = SearchField.create({
      size: "regular",
      placeholder: "Search Subtitles",
      label: "Search Subtitles",
      onInput: (text) => this.#find(text),
    });
    this.#search.element.id = "line-search";
    document.querySelector("#line-search").replaceWith(this.#search.element);
    this.#search.input.addEventListener("keydown", (event) => {
      if (event.key === "Enter") this.#showMatch(this.#matchAt + 1);
    });

    this.#follow = placeButton("#follow", {
      ...Semantics.button("secondary", "over"),
      label: "Follow",
      icon: icons.follow,
      onPress: () => this.#setFollowing(true),
    });

    this.#lines.addEventListener("click", (event) => {
      const row = event.target.closest("li");
      if (row) this.#onSeek(this.#cues[this.#rows.indexOf(row)].startTime);
    });
    const leave = () => this.#setFollowing(false);
    this.#lines.addEventListener("wheel", leave, { passive: true });
    this.#lines.addEventListener("touchmove", leave, { passive: true });
    this.#lines.addEventListener("keydown", (event) => {
      if (scrollKeys.includes(event.key)) leave();
    });
  }

  /** Back to how it is before a video has subtitles. */
  reset() {
    this.#state = "waiting";
    this.#cues = [];
    this.#rows = [];
    this.#bookmarks = [];
    this.#currentIndex = -1;
    this.#playedWords = -1;
    this.#isFollowing = true;
    this.#mode = "lines";
    this.#modeControl.select("lines");
    this.#search.setValue("");
    this.#find("");
    this.#lines.replaceChildren();
    this.#bookmarkList.replaceChildren();
    this.#drawMode();
  }

  /** The lines to show. An empty list is a video without subtitles. */
  setCues(cues) {
    this.#cues = cues;
    this.#state = cues.length > 0 ? "ready" : "none";
    this.#rows = cues.map((cue) => {
      const line = el("button", "line");
      line.type = "button";
      if (cue.words) line.append(...cue.words.flatMap((word, index) => [index > 0 && " ", el("span", "", word.text)]).filter(Boolean));
      else line.textContent = cue.text;
      return el("li", "ahead", line);
    });
    this.#lines.replaceChildren(...this.#rows);
    this.#drawBookmarks();
    this.#drawMode();
  }

  setFailed() {
    this.#state = "failed";
    this.#drawMode();
  }

  setBookmarks(bookmarks, canWrite) {
    this.#bookmarks = bookmarks;
    this.#canWrite = canWrite;
    this.#drawBookmarks();
    this.#drawMode();
  }

  /** Marks the line that is spoken at `time`, and in it the words that were said. */
  update(cueIndex, time) {
    if (cueIndex !== this.#currentIndex) {
      const from = Math.max(Math.min(cueIndex, this.#currentIndex), 0);
      const to = Math.max(cueIndex, this.#currentIndex);
      this.#currentIndex = cueIndex;
      this.#playedWords = -1;
      for (let index = from; index <= to && index < this.#rows.length; index++) this.#drawRow(index);
      if (this.#isFollowing) this.#center(this.#rows[cueIndex]);
    }

    const cue = this.#cues[cueIndex];
    if (!cue?.words) return;
    const count = playedWordCount(cue, time, true);
    if (count === this.#playedWords) return;
    this.#playedWords = count;
    this.#rows[cueIndex].querySelectorAll("span").forEach((word, index) => word.classList.toggle("ahead", index >= count));
  }

  // MARK: - Drawing

  #drawRow(index) {
    const row = this.#rows[index];
    const isCurrent = index === this.#currentIndex;
    row.classList.toggle("ahead", index > this.#currentIndex);
    row.toggleAttribute("aria-current", isCurrent);
    for (const word of row.querySelectorAll("span.ahead")) word.classList.remove("ahead");
    if (isCurrent && !row.firstChild.dataset.corner) {
      // Only the line that is spoken has a face, so only it needs corners.
      row.firstChild.dataset.corner = "8";
      DesignPlayground.continuousCorners(row);
    }
  }

  #drawBookmarks() {
    this.#rows.forEach((row, index) => {
      row.classList.toggle("bookmarked", this.#bookmarks.some((bookmark) => bookmarkMatchesCue(bookmark, this.#cues[index])));
    });

    this.#bookmarkList.replaceChildren(
      ...this.#bookmarks.map((bookmark) => {
        const line = el("button", "line", el("small", "", formatTime(bookmark.startTime)), bookmark.text);
        line.type = "button";
        line.addEventListener("click", () => this.#onSeek(bookmark.startTime));
        const remove =
          this.#canWrite &&
          ActionButton.create({
            ...Semantics.button("quiet", "row"),
            iconOnly: true,
            label: "Remove Bookmark",
            icon: icons.remove,
            onPress: () => this.#onRemoveBookmark(bookmark.id),
          }).element;
        return el("li", "", line, remove);
      }),
    );
    DesignPlayground.continuousCorners(this.#bookmarkList);
  }

  /** Shows the list that was chosen, or the words that stand in for it when there is nothing to list. */
  #drawMode() {
    const isLines = this.#mode === "lines";
    const hasLines = isLines && this.#state === "ready";
    const hasBookmarks = !isLines && this.#bookmarks.length > 0;

    this.#lines.hidden = !hasLines;
    this.#bookmarkList.hidden = !hasBookmarks;
    this.#search.element.hidden = !hasLines;
    this.#matchCount.hidden = !hasLines || this.#search.input.value.trim() === "";
    this.#follow.element.hidden = !hasLines || this.#isFollowing;

    const words = (() => {
      if (hasLines || hasBookmarks) return null;
      if (!isLines) {
        const how = this.#canWrite ? "Bookmark a line while it is spoken, with the Bookmark button." : "Bookmarks that you make in the app appear here.";
        return ["No Bookmarks", how];
      }
      switch (this.#state) {
        case "waiting":
          return ["", "Loading subtitles"];
        case "failed":
          return ["Failed to load subtitles", "The subtitles are in iCloud, but the page could not download them."];
        default:
          return ["No Subtitles", "No subtitles available for this video"];
      }
    })();
    this.#empty.hidden = words === null;
    if (words) [this.#empty.children[0].textContent, this.#empty.children[1].textContent] = words;
  }

  // MARK: - Following and searching

  #setFollowing(isFollowing) {
    if (isFollowing === this.#isFollowing) return;
    this.#isFollowing = isFollowing;
    this.#follow.element.hidden = isFollowing || this.#lines.hidden;
    if (isFollowing) this.#center(this.#rows[this.#currentIndex]);
  }

  /** Brings a line to the middle of the list, without moving the page around it. */
  #center(row) {
    if (!row || this.#lines.hidden) return;
    const top = row.offsetTop - (this.#lines.clientHeight - row.offsetHeight) / 2;
    const isCalm = matchMedia("(prefers-reduced-motion: reduce)").matches;
    this.#lines.scrollTo({ top, behavior: isCalm ? "auto" : "smooth" });
  }

  #find(text) {
    for (const index of this.#matches) this.#rows[index]?.classList.remove("match");
    this.#matches = matchingCueIndexes(this.#cues, text);
    for (const index of this.#matches) this.#rows[index].classList.add("match");

    const count = this.#matches.length;
    this.#matchCount.textContent = count === 0 ? "No Matches" : count === 1 ? "1 Match" : `${count} Matches`;
    this.#matchCount.hidden = text.trim() === "" || this.#lines.hidden;
    if (count > 0) this.#showMatch(0);
  }

  #showMatch(position) {
    if (this.#matches.length === 0) return;
    this.#matchAt = position % this.#matches.length;
    this.#setFollowing(false);
    this.#center(this.#rows[this.#matches[this.#matchAt]]);
  }
}
