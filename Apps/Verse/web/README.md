# Verse for the web (trial)

A trial of Verse in a browser: the library of the app in `../ios`, read from iCloud
with Apple's [CloudKit JS](https://developer.apple.com/documentation/cloudkitjs), and a player
with subtitles that follow the video. It is a static page without a build step. The controls
use the web part of [mu-ui](https://github.com/muukii/mu-ui), copied into `mu-ui/`.

It is a trial at <https://verse-web.mu-2bd.workers.dev>, with `production` and without writing.
Sign-in works with a real iCloud account; not everything after it was checked. See
"What was not tried yet".

## Run it

```bash
python3 -m http.server 8428 --directory Apps/Verse/web
```

Open `http://localhost:8428`. Without an API token the page shows a sample library: one
spoken file with subtitles, and the demo video of the app. Changes to the sample are not kept.

## Use your own library

1. Open [CloudKit Console](https://icloud.developer.apple.com/dashboard), choose the container
   `iCloud.app.muukii.verse`, then **Tokens & Keys** and **New API Token**. Choose
   **postMessage** for the sign-in callback, not URL Redirect: the page only hears the
   sign-in window through a message. Allow the origin `https://localhost:8428`. CloudKit
   Console takes no `http` origin, and iCloud answers `AUTHENTICATION_FAILED` to a page from an
   origin that is not allowed. A new token gets the same answer for some minutes, from some of
   Apple's servers and not from others. A token belongs to one environment.
2. Put the token into `apiToken` in `config.js`. It is not a secret: every page that uses
   CloudKit JS shows its token. The allowed origins are what protects it.
3. Set `environment`. A Debug build of the app keeps its library in `development`, a release
   build in `production`.
4. Serve the page over HTTPS. Make a certificate once, in the folder `.tmp` that Git ignores:

   ```bash
   mkdir -p .tmp && openssl req -x509 -newkey rsa:2048 -nodes -days 365 -subj "/CN=localhost" -addext "subjectAltName=DNS:localhost" -keyout .tmp/localhost-key.pem -out .tmp/localhost-cert.pem
   ```

   Then, with Python 3.14 or later:

   ```bash
   python3 -m http.server 8428 --bind localhost --directory Apps/Verse/web --tls-cert .tmp/localhost-cert.pem --tls-key .tmp/localhost-key.pem
   ```

5. Open `https://localhost:8428`. The browser warns once, because nobody else signed the
   certificate: continue to the page. Sign in with the Apple Account of the app. A sign-in
   lasts half an hour, or two weeks with "Keep me signed in". CloudKit JS keeps it in a cookie
   of the page, which scripts can read and which the browser also sends to the host of the page.

An account with **Advanced Data Protection** cannot sign in. Apple's window takes the password and
then says "Authentication Error. This action could not be completed." With the protection turned
off, the same account could sign in (2026-12-30). [Others saw the
same](https://github.com/brightdigit/MistKit/issues/486). The page cannot change this: the refusal
comes from Apple, before the page hears anything.

The page only reads. With `writesToICloud: true` it also saves the place in a video and the
bookmarks. Try that in `development` first, in this order:

1. In a Debug build of the app, play a video for a while, add a bookmark, and let it sync. The
   app then has made every kind of record and field in iCloud itself, with its own types.
2. Turn `writesToICloud` on, play a video in the page for more than five seconds, add a
   bookmark, and leave the video.
3. In the app, press **Sync Now** in Settings. Check that the place and the bookmark arrived
   and that the section shows no error.

The care is for this: a record that the app cannot read does not stop the rest of its sync,
but it stops the app from keeping its place in the changes of iCloud, so it reads them again
at every start and reports a failure. To recover, delete the record in CloudKit Console and
start the app again. The page writes only through the table in `src/library/schema.js` to
keep this from happening.

## What it does

- The list that the app calls History, in the three orders of the app, with a search.
- Playlists and their videos. The page does not change them.
- YouTube videos through YouTube's own player, as in the app. Imported audio and video
  through the file in iCloud.
- Subtitles from the transcript in iCloud: the line that is spoken is marked and kept in the
  middle, a click on a line jumps to it, and the words of a line light up as they are said.
- Loop, repeat of one line, seven speeds, and a search in the subtitles.
- Bookmarks, and the place in a video, saved as the app saves them.

Not in the page: adding videos, making subtitles (the app uses Apple's speech recognition on
the device), translation, downloads, live transcription, and editing subtitles or playlists.

## Where things are

- `src/library/schema.js` is the table of the records in iCloud, from
  `../ios/Library/Models`. Every record that the page writes goes through it.
  `identity.js` and `subtitle.js` are ports of the Swift files that their first lines name.
  Change the Swift files first.
- `src/cloud/zone.js` reads and writes the zone through CloudKit JS. `cloudkit-session.js`
  loads Apple's script and follows who is signed in. `fake-database.js` answers as CloudKit
  JS answers, in memory; the sample library and the tests run on it.
- `src/library/library.js` keeps the records and makes the lists. `session.js` holds the
  changes that the page makes.
- `src/player/player-model.js` is a port of the timing loop of the app's `PlayerModel.swift`.
  `youtube-player.js` and `media-player.js` are the two players that it drives.
- `src/views/` draws the list, the player and the subtitles. `src/main.js` connects them.
- `sample/` is the sample library. `how-verse-works.mp3` was spoken by a machine for this page.
- `styles.css` holds the layout and the parts that mu-ui does not have: the rows of the
  list, the lines of the subtitles and the bar of the position.
- `_headers` is the content security policy for a host that reads such a file, such as
  Cloudflare. The command above does not send it.

Apple's `cloudkit.js` is loaded from Apple. Its licence does not allow a copy in a repository.

## Update mu-ui

`mu-ui/` holds unchanged copies from commit `87e7307`. Do not edit them.

1. Copy the files of the same names from
   `plugins/mu-design-system/skills/mu-design-system/assets/web/` in mu-ui. Some are in
   folders there and lie side by side here.
2. Run the tests below. `tokens.js` and `semantics.js` add their styles to the page, and
   `_headers` allows them by hash. If a style changed, `mu-ui.test.js` fails. Put the new
   hash into `_headers`.
3. Write the new commit above.

## Check it

This needs Node.js 22.7 or later.

```bash
node --test 'Apps/Verse/web/tests/*.test.js'
```

The tests cover the form of the records, the names that the app gives them, the subtitles,
the reading and writing of the zone against `fake-database.js`, the lists, and the timing of
the player. They do not reach iCloud or YouTube.

## Deploy it

The site is <https://verse-web.mu-2bd.workers.dev>. Cloudflare Workers serves this folder without
a script, as it does for `../../AmbientLight/web`: `wrangler.jsonc` names the Worker, `_headers`
sets the response headers, and `.assetsignore` keeps the tests out. Try the page with your own library on `localhost`
first. `_headers` allows the hosts that this page is believed to need, and the command in
"Run it" does not send it, so a host that is missing there shows only after a deploy.

1. Sign in once with `npx wrangler login`, then:

   ```bash
   npx wrangler deploy --cwd Apps/Verse/web
   ```

2. Add the address that the command prints to the allowed origins of the API token in
   CloudKit Console.
3. Open the page with the developer tools open. A line that names the Content Security Policy
   means that `_headers` misses a host. Add it there and deploy again. The host of the files
   in iCloud is the likely one: read it in the Network panel on `localhost` before the deploy.
4. Check that the sample file can be read in parts, which Safari needs to play it. `206` means
   that it can. On 2026-12-30 the site answered `200`, the whole file, so the sample may not play
   in Safari:

   ```bash
   curl -s -o /dev/null -w '%{http_code}\n' -H 'Range: bytes=0-99' https://<the address>/sample/how-verse-works.mp3
   ```

The deploy sends the files as they are on your disk, so the token in `config.js` goes with
them. This repository is public: a token that you commit is public too. That is how CloudKit
JS is meant to be used, but allow only your own origins for it. The `config.js` in the repository
has no token: a deploy from a clean checkout replaces the site with the sample library.

The site uses `"production"`, so every person who uses the app can sign in. Apple opens the
development environment only to the members of the developer team. Each person
sees only their own library. Sign out before you change `environment`: the kept sign-in is
for the container, not for the environment.

Nothing deploys on its own after a merge.

## What was not tried yet

Most of what comes after the sign-in. Sign-in with a real API token works, in `development` from
`https://localhost:8428` and in `production`. The rest was only checked with the sample library,
with a stand-in for YouTube's player, and with a stand-in for CloudKit JS.

- Whether iCloud takes the types that the page sends with each field, and which error it
  gives for a record that exists already.
- The host of the files in iCloud, which `_headers` has to allow, and whether it lets a page
  of another origin download from it. The subtitles and imported files depend on it.
- Whether iCloud answers a save with the whole record. The page reads the record again when it
  does not.
- What iCloud answers for a kept sign-in that it no longer takes. The page handles
  `AUTHENTICATION_REQUIRED` from any request, by dropping the kept sign-in and leading back to
  the sign-in screen. That closes a video that is open, a YouTube video too. If the page
  instead says "iCloud did not accept the page" at every load, delete the cookies of the
  page. If it asks to sign in again right after a sign-in, iCloud gives that answer to a
  sign-in that is still good, and `sync()` in `src/main.js` is where to look.
- A request that iCloud never answers. CloudKit JS sets no time limit, and neither does the
  page: syncing and bookmark changes then wait until the page is loaded again.
- That the app reads a record that the page wrote.
- That the names the page gives a record of progress are the app's. `tests/identity.test.js`
  compares them with a second implementation of the rule in `VerseRecordIdentity.swift`, not
  with a run of the Swift code.
- YouTube's real player: the first Play on an iPhone, a video with an advert, and videos whose
  owner does not allow them on other sites. The page says so for those.
- An imported file on an iPhone, and Safari and Firefox in general.

A second opinion on the code exists: four reviewers read it before the first deploy, each
with a second reader who tried to refute the findings, and two more pairs read the fixes.
What they found in the page is fixed. What they could not decide without the real services
is in the list above.
