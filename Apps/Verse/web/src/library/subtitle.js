// A port of `Subtitle.swift`, `String+HTML.swift` and the parts of the player that read subtitles.

/** Swift writes a date as the seconds since the start of 2001. */
const secondsFrom1970To2001 = 978_307_200;

const namedEntities = [
  ["&amp;", "&"],
  ["&lt;", "<"],
  ["&gt;", ">"],
  ["&quot;", '"'],
  ["&apos;", "'"],
  ["&#39;", "'"],
  ["&#x27;", "'"],
  ["&#x2F;", "/"],
  ["&nbsp;", " "],
];

/**
 * The text of a cue as the app shows it. The entities are replaced one after another, `&amp;`
 * first, so `&amp;lt;` becomes `<`; a bookmark made here has to hold the same text as one made
 * by the app.
 */
export function htmlDecoded(text) {
  let result = text;
  for (const [entity, character] of namedEntities) result = result.replaceAll(entity, character);

  for (let match; (match = /&#([0-9]+);/.exec(result)); ) {
    const code = Number(match[1]);
    const isScalar = code <= 0x10ffff && !(code >= 0xd800 && code <= 0xdfff);
    // As the app: at a number that is no character, the rest stays as it is.
    if (!isScalar) break;
    result = result.slice(0, match.index) + String.fromCodePoint(code) + result.slice(match.index + match[0].length);
  }
  return result;
}

/**
 * The file of a transcript as cues to show. `text` is decoded; `words` is null for a cue without
 * the time of each word. Throws for a file that the app could not read either.
 */
export function parseTranscript(json) {
  if (!Array.isArray(json?.cues)) throw new TypeError("The transcript has no cues.");
  const isTime = Number.isFinite;

  const cues = json.cues.map((cue) => {
    const { id, startTime, endTime, text, wordTimings } = cue ?? {};
    const isCue = Number.isInteger(id) && isTime(startTime) && isTime(endTime) && typeof text === "string";
    const hasWords = wordTimings !== undefined && wordTimings !== null;
    const areWords =
      !hasWords ||
      (Array.isArray(wordTimings) &&
        wordTimings.every((word) => typeof word?.text === "string" && isTime(word.startTime) && isTime(word.endTime)));
    if (!isCue || !areWords) throw new TypeError("The transcript has a cue that cannot be read.");
    return {
      id,
      startTime,
      endTime,
      text: htmlDecoded(text),
      words: hasWords && wordTimings.length > 0 ? wordTimings.map((word) => ({ ...word })) : null,
    };
  });

  const editedAt = json.manuallyEditedAt;
  return {
    cues,
    manuallyEditedAt: isTime(editedAt) ? new Date((editedAt + secondsFrom1970To2001) * 1000) : null,
  };
}

/** What a row shows. A cue with the time of each word shows its words, as the app does. */
export function cueText(cue) {
  return cue.words ? cue.words.map((word) => word.text).join(" ") : cue.text;
}

/**
 * The cue that is being said: the last one that started. It stays through a pause in the speech,
 * until the next cue starts. -1 before the first cue.
 */
export function currentCueIndex(cues, time) {
  let low = 0;
  let high = cues.length;
  while (low < high) {
    const middle = (low + high) >> 1;
    if (cues[middle].startTime > time) high = middle;
    else low = middle + 1;
  }
  return low - 1;
}

/**
 * How many words of a cue, from its first, are already said. In the current cue the word that
 * is being said counts; between two words, and in the other cues, only the words that ended.
 */
export function playedWordCount(cue, time, isCurrent) {
  const words = cue.words;
  if (!words) return 0;
  if (isCurrent) {
    const index = words.findIndex((word) => word.startTime <= time && time < word.endTime);
    if (index >= 0) return index + 1;
  }
  return words.findLastIndex((word) => time >= word.endTime) + 1;
}

/**
 * Whether a bookmark belongs to a cue: the middle of the bookmark lies in the cue. A new
 * transcript moves the cues a little, so the start alone would lose the bookmark.
 */
export function bookmarkMatchesCue(bookmark, cue) {
  const middle = (bookmark.startTime + bookmark.endTime) / 2;
  return cue.startTime <= middle && middle < cue.endTime;
}

/** `m:ss`, or `h:mm:ss` from one hour. */
export function formatTime(seconds) {
  const total = Number.isFinite(seconds) ? Math.max(0, Math.trunc(seconds)) : 0;
  const hours = Math.trunc(total / 3600);
  const minutes = Math.trunc((total % 3600) / 60);
  const two = (number) => String(number).padStart(2, "0");
  return hours > 0 ? `${hours}:${two(minutes)}:${two(total % 60)}` : `${minutes}:${two(total % 60)}`;
}

/** The cues whose shown text holds the words that are searched for. */
export function matchingCueIndexes(cues, query) {
  const wanted = query.trim().toLowerCase();
  if (!wanted) return [];
  return cues.flatMap((cue, index) => (cueText(cue).toLowerCase().includes(wanted) ? [index] : []));
}
