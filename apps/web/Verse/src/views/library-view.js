import { browserStorage } from "../storage.js";

const sortKey = "verse.historySort";
const sorts = [
  ["Manual", "manual"],
  ["Last Played", "lastPlayed"],
  ["Date Added", "dateAdded"],
];

/** What stands in for a picture: sound for a file to listen to, a screen for one to watch. */
const placeholders = {
  audio: "M4 10V14M8 6V18M12 3V21M16 7V17M20 10V14",
  video: "M4 6H20V18H4ZM10 9.5L14.5 12L10 14.5Z",
};

const el = (tag, className, ...children) => {
  const node = document.createElement(tag);
  if (className) node.className = className;
  node.append(...children.filter(Boolean));
  return node;
};

const relativeTime = new Intl.RelativeTimeFormat("en", { numeric: "auto" });

/** "2 days ago", in the largest unit that fits. */
function formatAge(timestamp, now = Date.now()) {
  const units = [
    ["year", 31_536_000_000],
    ["month", 2_592_000_000],
    ["week", 604_800_000],
    ["day", 86_400_000],
    ["hour", 3_600_000],
    ["minute", 60_000],
  ];
  const elapsed = timestamp - now;
  for (const [unit, length] of units) {
    if (Math.abs(elapsed) >= length) return relativeTime.format(Math.round(elapsed / length), unit);
  }
  return "just now";
}

/**
 * The list of videos: the whole library, which the app calls History, or one playlist.
 * It draws again whenever the library changes.
 */
export class LibraryView {
  #library;
  #playlistID = null;
  #query = "";
  #sort = sorts.some(([, value]) => value === browserStorage.read(sortKey)) ? browserStorage.read(sortKey) : "manual";

  #root = document.querySelector("#library");
  #title = document.querySelector("#library-title");
  #count = document.querySelector("#library-count");
  #list = document.querySelector("#videos");
  #empty = document.querySelector("#library-empty");
  #sortControl;

  constructor({ library }) {
    this.#library = library;
    this.#sortControl = SegmentedControl.create({
      ...Semantics.choice("setting", "row"),
      options: sorts,
      value: this.#sort,
      label: "Sort",
      onChange: (value) => {
        this.#sort = value;
        browserStorage.write(sortKey, value);
        this.#draw();
      },
    });
    document.querySelector("#sort").replaceWith(this.#sortControl.element);
    this.#sortControl.element.id = "sort";
    library.addEventListener("change", () => this.#draw());
  }

  /** Shows one playlist, or the whole library for null. */
  show(playlistID) {
    this.#playlistID = playlistID;
    this.#root.hidden = false;
    this.#draw();
  }

  hide() {
    this.#root.hidden = true;
  }

  setQuery(query) {
    this.#query = query;
    this.#draw();
  }

  #draw() {
    if (this.#root.hidden) return;
    const playlist = this.#playlistID && this.#library.playlist(this.#playlistID);
    const all = playlist ? this.#library.playlistVideos(playlist.id) : this.#library.videos();
    // A playlist keeps the order that it has in the app.
    const videos = playlist
      ? this.#library.playlistVideos(playlist.id, { query: this.#query })
      : this.#library.videos({ sort: this.#sort, query: this.#query });

    this.#title.textContent = playlist ? playlist.name : "History";
    this.#count.textContent = all.length === 1 ? "1 video" : `${all.length} videos`;
    this.#sortControl.element.hidden = Boolean(playlist) || all.length < 2;
    this.#list.replaceChildren(...videos.map((video) => el("li", "", this.#row(video))));
    this.#drawEmpty(all.length, videos.length, Boolean(playlist));
    DesignPlayground.continuousCorners(this.#root);
  }

  #drawEmpty(total, shown, isPlaylist) {
    const [heading, text] = this.#empty.children;
    this.#empty.hidden = shown > 0;
    if (total > 0) {
      heading.textContent = "No Results";
      text.textContent = `No title or author has "${this.#query.trim()}" in it.`;
    } else if (isPlaylist) {
      heading.textContent = "No Videos";
      text.textContent = "Add videos to this playlist in the Verse app.";
    } else {
      heading.textContent = "No Videos Yet";
      text.textContent = "Add a video in the Verse app. It appears here once the app has synced with iCloud.";
    }
  }

  #row(video) {
    const progress = this.#library.progress(video.id);
    const isPlayed = progress?.position > 0 && video.duration > 0;

    const picture = el("span", "picture", this.#picture(video));
    picture.dataset.corner = "8";
    if (isPlayed) {
      const played = el("i", "played");
      played.style.setProperty("--played", `${Math.min(progress.position / video.duration, 1) * 100}%`);
      picture.append(played);
    }

    const link = el(
      "a",
      "video",
      picture,
      el(
        "span",
        "video-words",
        el("strong", "", video.title ?? video.videoID),
        video.author && el("span", "", video.author),
        el("small", "", formatAge(video.createdAt)),
      ),
    );
    link.href = `#video/${video.id}`;
    link.dataset.corner = "14";
    return link;
  }

  #picture(video) {
    const placeholder = () => {
      const kind = video.mediaKind === "audio" ? "audio" : "video";
      const drawing = el("span", "placeholder");
      drawing.innerHTML = `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${placeholders[kind]}"/></svg>`;
      return drawing;
    };
    if (video.source !== "youtube") return placeholder();

    // From the id, not from the address in the record: the page loads pictures from YouTube only.
    const image = el("img");
    image.alt = "";
    image.loading = "lazy";
    image.src = `https://i.ytimg.com/vi/${encodeURIComponent(video.videoID)}/mqdefault.jpg`;
    image.addEventListener("error", () => image.replaceWith(placeholder()), { once: true });
    return image;
  }
}
