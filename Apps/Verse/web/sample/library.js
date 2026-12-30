import { identityKey, recordIdentity } from "../src/library/identity.js";

const day = 86_400_000;

const string = (value) => ({ value, type: "STRING" });
const double = (value) => ({ value, type: "DOUBLE" });
const whole = (value) => ({ value, type: "INT64" });
const timestamp = (value) => ({ value, type: "TIMESTAMP" });
const file = (downloadURL) => ({ value: { downloadURL }, type: "ASSETID" });

/**
 * A small library, as records in the form that iCloud gives them, for a page without an account.
 * The spoken file was made for this page; the other video is the one that the app offers as its
 * demo, and it has no subtitles, as a video that the app did not transcribe yet.
 */
export async function sampleRecords(now = Date.now()) {
  const spoken = "5A4D504C-0000-4000-8000-000000000001";
  const playlist = "5A4D504C-0000-4000-8000-000000000010";
  const demo = await recordIdentity(identityKey.youtubeVideo("JKpsGXPqMd8"));
  const named = async (key, recordType, fields) => ({ recordName: await recordIdentity(key), recordType, fields });

  return [
    {
      recordName: spoken,
      recordType: "VerseVideo",
      fields: {
        videoID: string("local-sample"),
        url: string(""),
        title: string("How Verse works"),
        author: string("Sample"),
        createdAt: timestamp(now - 2 * day),
        source: string("importedFile"),
        mediaKind: string("audio"),
        fileExtension: string("mp3"),
        sortOrder: string("g"),
        duration: double(28.8),
        original: file("sample/how-verse-works.mp3"),
      },
    },
    {
      recordName: demo,
      recordType: "VerseVideo",
      fields: {
        videoID: string("JKpsGXPqMd8"),
        url: string("https://www.youtube.com/watch?v=JKpsGXPqMd8"),
        title: string("The demo video of the app"),
        createdAt: timestamp(now - 9 * day),
        source: string("youtube"),
        sortOrder: string("m"),
      },
    },
    await named(identityKey.transcript(spoken), "VerseTranscript", {
      videoID: string(spoken),
      revision: string("1"),
      updatedAt: timestamp(now - 2 * day),
      document: file("sample/how-verse-works.json"),
    }),
    await named(identityKey.progress(spoken), "VersePlaybackProgress", {
      videoID: string(spoken),
      position: double(8.2),
      playedAt: timestamp(now - day),
    }),
    {
      recordName: "5A4D504C-0000-4000-8000-000000000020",
      recordType: "VerseSubtitleBookmark",
      fields: {
        startTime: double(11.885),
        endTime: double(13.7),
        text: string("Click a line to jump to it."),
        createdAt: timestamp(now - day),
        videoID: string(spoken),
      },
    },
    {
      recordName: playlist,
      recordType: "VersePlaylist",
      fields: { name: string("Listening practice"), createdAt: timestamp(now - 2 * day), updatedAt: timestamp(now - day) },
    },
    await named(identityKey.playlistEntry(playlist, spoken), "VersePlaylistEntry", {
      order: whole(0),
      addedAt: timestamp(now - 2 * day),
      playlistID: string(playlist),
      videoID: string(spoken),
    }),
    await named(identityKey.playlistEntry(playlist, demo), "VersePlaylistEntry", {
      order: whole(1),
      addedAt: timestamp(now - day),
      playlistID: string(playlist),
      videoID: string(demo),
    }),
  ];
}
