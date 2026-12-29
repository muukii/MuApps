import assert from "node:assert/strict";
import { test } from "node:test";

import {
  bookmarkMatchesCue,
  cueText,
  currentCueIndex,
  formatTime,
  htmlDecoded,
  matchingCueIndexes,
  parseTranscript,
  playedWordCount,
} from "../src/library/subtitle.js";

const file = {
  cues: [
    { id: 4, startTime: 1, endTime: 3, text: "it&#39;s &amp; that" },
    {
      id: 9,
      startTime: 5,
      endTime: 8,
      text: "Hello big world",
      wordTimings: [
        { text: "Hello", startTime: 5, endTime: 5.5 },
        { text: "big", startTime: 6, endTime: 6.4 },
        { text: "World", startTime: 6.4, endTime: 8 },
      ],
    },
    { id: 12, startTime: 8, endTime: 10, text: "the end", wordTimings: [] },
  ],
  manuallyEditedAt: 0.5,
};
const { cues } = parseTranscript(file);

test("a transcript gives its cues with decoded text", () => {
  assert.equal(cues.length, 3);
  assert.deepEqual(cues[0], { id: 4, startTime: 1, endTime: 3, text: "it's & that", words: null });
  assert.equal(cues[1].words.length, 3);
});

test("a cue with an empty list of words is a plain cue", () => {
  assert.equal(cues[2].words, null);
});

test("the time of a manual edit counts from 2001, as Swift writes it", () => {
  assert.equal(parseTranscript(file).manuallyEditedAt.toISOString(), "2001-01-01T00:00:00.500Z");
  assert.equal(parseTranscript({ cues: [] }).manuallyEditedAt, null);
});

test("a file that is no transcript is refused", () => {
  assert.throws(() => parseTranscript({}), TypeError);
  assert.throws(() => parseTranscript(null), TypeError);
  assert.throws(() => parseTranscript({ cues: [{ id: 1, startTime: 0, endTime: 1 }] }), TypeError);
  assert.throws(() => parseTranscript({ cues: [{ id: 1.5, startTime: 0, endTime: 1, text: "" }] }), TypeError);
  assert.throws(() => parseTranscript({ cues: [{ id: 1, startTime: "0", endTime: 1, text: "" }] }), TypeError);
  assert.throws(
    () => parseTranscript({ cues: [{ id: 1, startTime: 0, endTime: 1, text: "", wordTimings: [{ text: "a" }] }] }),
    TypeError,
  );
});

test("entities are decoded in the app's order", () => {
  assert.equal(htmlDecoded("&lt;b&gt; &quot;a&quot; &apos;b&apos; &#x27;c&#x27; 1&#x2F;2&nbsp;x"), "<b> \"a\" 'b' 'c' 1/2 x");
  assert.equal(htmlDecoded("&amp;lt;"), "<");
  assert.equal(htmlDecoded("don&#8217;t &#128512;"), "don\u2019t \u{1F600}");
  assert.equal(htmlDecoded("&#38;#39;"), "'");
  assert.equal(htmlDecoded("&#x41; &copy;"), "&#x41; &copy;");
});

test("at a number that is no character, the rest stays", () => {
  assert.equal(htmlDecoded("&#65;&#55296;&#66;"), "A&#55296;&#66;");
  assert.equal(htmlDecoded("&#99999999999;&#66;"), "&#99999999999;&#66;");
});

test("a row shows the words of a timed cue, and the text of a plain one", () => {
  assert.equal(cueText(cues[0]), "it's & that");
  assert.equal(cueText(cues[1]), "Hello big World");
});

test("the current cue is the last one that started", () => {
  assert.equal(currentCueIndex([], 3), -1);
  assert.equal(currentCueIndex(cues, 0.99), -1);
  assert.equal(currentCueIndex(cues, 1), 0);
  assert.equal(currentCueIndex(cues, 2.9), 0);
  assert.equal(currentCueIndex(cues, 4), 0, "it stays through a pause");
  assert.equal(currentCueIndex(cues, 5), 1);
  assert.equal(currentCueIndex(cues, 8), 2);
  assert.equal(currentCueIndex(cues, 1000), 2);
});

test("in the current cue, the word that is being said counts as said", () => {
  assert.equal(playedWordCount(cues[1], 4.9, true), 0);
  assert.equal(playedWordCount(cues[1], 5, true), 1);
  assert.equal(playedWordCount(cues[1], 5.7, true), 1, "between two words, only those that ended");
  assert.equal(playedWordCount(cues[1], 6.2, true), 2);
  assert.equal(playedWordCount(cues[1], 6.4, true), 3);
});

test("in the other cues, only the words that ended count", () => {
  assert.equal(playedWordCount(cues[1], 6.2, false), 1);
  assert.equal(playedWordCount(cues[1], 0, false), 0);
  assert.equal(playedWordCount(cues[1], 100, false), 3);
  assert.equal(playedWordCount(cues[0], 100, false), 0, "a plain cue has no words");
});

test("a bookmark belongs to the cue that holds its middle", () => {
  const cue = { startTime: 10, endTime: 14 };
  assert.ok(bookmarkMatchesCue({ startTime: 10, endTime: 14 }, cue));
  assert.ok(bookmarkMatchesCue({ startTime: 9, endTime: 11 }, cue), "the middle is at the start");
  assert.ok(!bookmarkMatchesCue({ startTime: 13, endTime: 15 }, cue), "the middle is at the end");
  assert.ok(!bookmarkMatchesCue({ startTime: 2, endTime: 4 }, cue));
});

test("a time is written as the app writes it", () => {
  assert.equal(formatTime(0), "0:00");
  assert.equal(formatTime(59.9), "0:59");
  assert.equal(formatTime(60), "1:00");
  assert.equal(formatTime(3599), "59:59");
  assert.equal(formatTime(3600), "1:00:00");
  assert.equal(formatTime(3725), "1:02:05");
  assert.equal(formatTime(-3), "0:00");
  assert.equal(formatTime(Number.NaN), "0:00");
});

test("a search looks at what the rows show, whatever the case", () => {
  assert.deepEqual(matchingCueIndexes(cues, "WORLD"), [1]);
  assert.deepEqual(matchingCueIndexes(cues, " th "), [0, 2]);
  assert.deepEqual(matchingCueIndexes(cues, "   "), []);
  assert.deepEqual(matchingCueIndexes(cues, "nothing"), []);
});
