# MuApps - Distribution Specification

## Application startup

- Each app under `Apps/<App>/ios/` creates its own default container on first launch and restores it on subsequent launches. Windows and native Settings scenes share the same services. Documents and camera galleries remain local to their windows.
- If the container record cannot be read or services fail to open, the app shows the error and offers **Retry**. Retrying reopens the same storage for all windows.
- Each container starts with fresh preferences and local storage. Earlier local settings, bookmarks, LUTs, downloads and databases are left in their original locations. Tinycurve and Verse continue to sync with the same CloudKit databases, so cloud records may reappear.
- Färg Shortcuts use the editor’s LUT library. Tinycurve publishes its default container in the App Group for widgets, App Intents and the Share extension.
- [Mood](../Apps/Mood/ios/docs/SPECIFICATION.md) opens directly in the shared Färg camera with its own bundled Looks and preferences. It has an independent iPhone scheme and is outside the automatic distribution catalogs.

## Distribution Boundary
- App Store Connect uploads and Ad Hoc OTA installation are independent distribution paths.

## Ad Hoc installation with Tuist Previews
- Testers with access to the private Tuist project install signed builds on registered iPhones and iPads using the preview link in the Actions summary or the project's `adhoc` track. GitHub Pages is no longer a distribution target.
- Per-app **Deploy · App** workflows share `deploy-app.yml` and publish only the iOS schemes affected by a push to `main`, using app files, declared dependencies and shared build configuration. Docs, app-local tests, store metadata, tools, experiments, catalog edits and workflow changes alone skip publication. Pull requests never publish.
- Each selected scheme archives, exports and shares directly with Tuist on one runner. Signed IPAs stay out of GitHub Actions artifacts. Jobs queue per scheme and check for superseding changes on each attempt. Failed jobs can be rebuilt independently.
- **Publish Ad Hoc previews to Tuist** supports manual dispatch on `main` with an optional app name or scheme. Leaving it blank publishes all five previews. Each job runs `mise publish <scheme> --only tuist --yes`. CI uses the Tuist project configured at the repository root and authenticates with GitHub OIDC. See [Ad Hoc distribution](ADHOC_DISTRIBUTION.md) for setup and real-device verification.

## Tinycurve Home Sync Status
- Home reveals sync status in `FluidGroup/swiftui-list-support`'s `PullingControl` area when pulled down. It shows process-wide iCloud activity separately from selected-Vault upload waiting state, without asserting cross-device convergence. The detailed interaction and refresh boundary are recorded in `Apps/Journal/ios/docs/SPECIFICATION.md`.

## Tinycurve Capture Availability

- Journaling Suggestions capture is removed from the composer, onboarding, Quick Capture modes, and app dependencies/entitlements. Existing saved Suggestion entries and drafts retain their payload, media, display, and sync compatibility. See `Apps/Journal/ios/docs/SPECIFICATION.md` for the current capture contract.
- Share review and posting keep one copy of equivalent HTTP(S) URLs, comparing scheme/host case, default ports, and empty root paths while retaining the first original URL. Paths, queries, and fragments that identify different destinations remain separate. See `Apps/Journal/ios/docs/SPECIFICATION.md` for the comparison boundary.

## App Store Connect Deployment
- On a Mac, `mise publish [app-or-scheme]` accepts one catalog name or scheme, including Färg/Farg and Journal/Tinycurve. A selected app publishes to its supported destinations. Unknown or ambiguous names and unsupported explicit destinations fail before signing. Actions uses `mise publish <app> --only asc --yes` for full-platform uploads. With no app specified, `mise publish` confirms once before publishing all Ad Hoc previews to Tuist and uploading all catalog apps to App Store Connect. `--only tuist|asc` limits the destination; `--dry-run` lists the targets offline. All Ad Hoc exports must succeed before a combined run uploads anything. Failures during upload are reported without skipping later apps.
- `mise deploy <app>` is the canonical archive and App Store Connect upload command. It requires one explicit app, validates the catalog and Git state before archiving, blocks dirty-worktree uploads by default, and supports `--dry-run` for a mutation-free, authenticated Apple API preflight (no archive/upload). It deploys every platform configured for that app; `--platform iOS|macOS|tvOS` narrows an invocation to one configured platform for a partial retry.
- Verse, Journal/Tinycurve, AmbientLight, and Färg are listed in `.mise/appstore-apps.json` with the Apple Developer Team ID, scheme, main app bundle ID, project path, and non-empty platform list. Verse and Tinycurve deploy iOS and native macOS builds, AmbientLight deploys iOS and tvOS builds, and Färg deploys iOS only.
- Before any generation/archive, pinned ASC CLI 6.5.3 resolves the app by bundle ID and reuses the single `PREPARE_FOR_SUBMISSION` version per selected platform. When none exists, it selects the next numeric version (or `1.0.0` without history) and creates it only on real deployment, with manual release. An app can name its `next_version` in the catalog (Dusklit: `3.1`): it replaces the next number until the store reaches it, and while an earlier version is on its way to the store, its builds are uploaded for TestFlight without creating the version. Ambiguous versions or failed API responses stop the whole invocation. The preparing version becomes `MARKETING_VERSION`; ASC's next build number across that platform's processed builds and in-flight uploads becomes `CURRENT_PROJECT_VERSION`, starting at 1 only when no builds exist. Dry runs preview version creation without mutating App Store Connect.
- These numbers override development defaults for the archive and embedded extensions without modifying source version files. The archived app's bundle ID and all app/extension version values must match the plan; Xcode export renumbering is disabled. After all archives complete, version/state/build selection is rechecked before any upload, and changes abort the invocation. This does not reserve a number against external concurrent uploads.
- Local deploys resolve the App Store Connect Key ID, Issuer ID, and private key document from 1Password references in the gitignored `.mise.local.toml`. CI supplies `MUAPPS_ASC_KEY_ID`, `MUAPPS_ASC_ISSUER_ID`, and `MUAPPS_ASC_PRIVATE_KEY` (raw p8 PEM) together; partial environment credentials fail rather than falling back to 1Password. GitHub Actions always requires environment credentials. Credentials are validated before archiving, never printed, and the private key file is restricted to a temporary directory removed when the command exits.
- The `Deploy to App Store Connect` GitHub Actions workflow calls the same `mise deploy` task. Manual dispatch requires one catalog app, supports all of that app's platforms or an explicit platform retry, and defaults to a non-uploading dry run. Per-app workflows call it on pushes to `main` after checking the complete before/after Git diff. Only catalog apps affected by app code/resources/settings, listed `dependency_paths`, or shared Tuist/toolchain configuration upload, using all configured platforms. App-local tests/docs, experiments, non-catalog apps, and deployment-only changes do not initiate uploads. Empty selection and selection failures never contact Apple.
- Both workflows use the existing `ASC_TEAM_KEY_ID`, `ASC_TEAM_ISSUER_ID`, and `ASC_TEAM_KEY_CONTENT` repository Secrets; automatic pushes need no personal dispatch token. Uploads of the same app are serialized across branches and platforms without interrupting an active upload. Automatic invocations skip superseded app revisions after entering the concurrency group, but retain an earlier deployment when only another app changed. The triggering revision is uploaded; GitHub may replace pending runs and does not guarantee execution order. Failed/skipped uploads require a manual retry of the latest `main`. No App Store review submission or public release is performed. See `docs/APPSTORE_DEPLOYMENT.md` for path policy, setup, and retries.
- After a live upload from `main`, a Linux job gives each uploaded build to the external TestFlight groups named in the app's `testflight_external_groups` catalog setting. Apps without the setting are never distributed externally. The job matches group names exactly among external groups, waits up to 60 minutes for Apple to process that exact version and build, attaches the groups, and submits the build for beta review when required. While another build of the same version is in beta review, the build is skipped with a warning. The manual `Distribute to TestFlight` workflow retries one uploaded build and defaults to a dry run. See `docs/APPSTORE_DEPLOYMENT.md`.
- Both Ad Hoc and App Store Connect deployments resolve the public `VergeGroup/swift-cloud-kit-stack` dependency without a package access token.
- The deploy task installs Tuist dependencies, generates the workspace, and finishes every requested platform archive before beginning uploads. It signs each archived app and nested extension with its discovered platform entitlements, then exports and uploads each platform sequentially through Xcode's App Store Connect authentication options. The uploads are not atomic; after a partial failure, rerun only the failed platform with `--platform`.
- Before signing, entitlement placeholders are resolved from each target's effective build settings for the selected configuration and platform. Missing settings, unresolved placeholders, and invalid APNs environment values stop the deployment. The signed archive must retain every resolved entitlement before upload can begin; distribution-profile processing and installed-build Push delivery require separate verification.

## Local Build Coverage
- Local workspace generation accepts Xcode 27.2 and 27.3. Both CI distribution paths use Xcode 27.2. App deployment targets are unchanged.
- `mise test` is the canonical local verification command. It installs Tuist dependencies, generates the workspace, builds the generated `MuApps-Workspace` scheme for testing, and runs every workspace unit-test bundle on an iOS Simulator. It then compiles Dusklit for Apple TV, also when a test has failed, and passes only if both succeed.
- Tinycurve UI tests are not executed by the basic local gate by default; `MUAPPS_TEST_SKIP_UI_TESTS=false` executes them. The Simulator destination and xcresult path are also overridable through environment variables.
- Active experiments include AudioTimelinePlayground, ChatGPTPlanDemo, CodexPet, ColorPlayground, HearAugment, HelloWorld, SafariReactor, and TabLab.
- Experiments are not included in App Store Connect deployment.
- Archived experiments remain under `Experiments/` but are omitted from the root workspace.

---

# ChatGPT Plan Demo - Experiment Specification

- On iPhone, iPad and Mac, edit **Prompt** or choose **Examples**. **Instructions** is optional. **Review Request** opens the shared ChatGPT sheet and is disabled for a blank prompt.
- On Mac, press **⌘Return** to review the request. **Continue with ChatGPT** opens the default browser. Keep the sheet open while signing in, then return to the demo to choose a model.
- Review the text and connect a ChatGPT account. Choose an available model and tap **Send** to submit the request using that account's plan. **Cancel** stops an active request. **Done** returns to the editor with the draft intact.
- **Request details** shows the requested model, the detected response format and any token counts returned by OpenAI. Switching accounts clears the previous response and details.
- Demo credentials are stored separately from Verse. The demo is a local experiment outside release distribution.

---

# AudioTimeline Playground - Experiment Specification

## Overview

An iPhone/iPad experiment for exercising the independent local-file AudioTimeline package. Launch restores the saved session, or generates a 16-second, 120 BPM reference melody and an empty microphone track. No network or Verse integration is required. It is registered in the Tuist workspace and local build gate, outside release distribution.

## Controls

- The editor uses a charcoal canvas and lavender accents in either system appearance. A seconds ruler, proportional waveform clips, a thin lavender playhead and a selected-clip outline make the shared timeline the main view. Waveforms sample the actual source file off the UI executor; unavailable previews do not replace transport error handling.
- Transport shows elapsed/total time, Play/pause, rewind, seek and a 0.5×–2× rate menu. These remain available during a take. Scrubbing previews locally and commits one seek on release.
- A safe-area tool dock exposes Add (audio import or an empty track), Mix, Loop, Record/Finish and Save. Mix, loop and recording settings use native, dismissible sheets. Tapping an empty lane or the recording destination opens recording settings. Session actions in the header offer confirmed restore/demo replacement. Native scrolling keeps controls reachable on smaller screens and at larger text sizes.
- Repeat range loops within the document, with a minimum length of 100 ms. Turn it off to edit the start/end sliders. Invalid ranges produce an error.
- Import audio copies a local file into a new track. Add recording track creates an empty track and selects it as the recording destination. Each track has volume/mute and removal controls. Tapping a clip opens its placement and source-mapping inspector; placement can be adjusted in 0.25-second steps. Document edits pause playback and require the current take to be finished first.
- Record over audio requests microphone permission, starts/resumes playback and records into the selected track. A red REC/ARMED indicator distinguishes active and paused capture. The alignment control applies a manual offset to the next take. Finish take pauses, finalizes mapped clip regions and saves the session. Use headphones; microphone input is not monitored.

## Persistence and lifecycle

- Save session writes document JSON and keeps caller-owned media in the app's Files folder. Relative filenames are resolved against that folder on restoration, including after a container path change. Restore saved session and Load 16-second demo confirm before replacing edits. Restore is paused at zero, at 1× with looping off.
- Startup/restore errors preserve the snapshot and current document. A failed initial restore cannot automatically overwrite it with an empty document. Removing clips/tracks or loading the demo does not automatically delete media; retained files can be inspected in Files.
- Backgrounding, audio interruption and active device disconnection finalize capture, pause the transport, release engine I/O, save and deactivate the host audio session. Resume is explicit. Pending microphone permission work is cancelled on background; inactive permission dialogs do not cancel it.
- The app reports file, permission, input and engine errors. Real-device microphone timing, Bluetooth and route/interruption recovery need hardware verification; Simulator unit tests do not establish them.

---

# CodexPet - Product Specification

## Overview

CodexPet is an experimental SwiftUI app for previewing Codex Desktop custom pet sprite atlases on iPhone and iPad.

## Core Features

### 1. Bundled Codex Pets
- Includes the local Mofu Monkey and Mofu Monkey Dot Codex pet atlases as app-bundled PNG spritesheets.
- Uses the Codex custom pet atlas contract: 8 columns, 9 animation rows, and 192 x 208 pixel cells.
- Provides a segmented picker for switching between the bundled soft plush and pixel-art variants.

### 2. Sprite Animation Playback
- Plays all Codex pet states: idle, running-right, running-left, waving, jumping, failed, waiting, running, and review.
- Uses a SwiftUI timeline to select frames from the current animation row.
- Applies smooth interpolation for the plush pet and nearest-neighbor interpolation for the pixel-art pet.

### 3. Playground Motion
- Shows the pet in a full-screen stage with state controls at the bottom.
- Moves the pet horizontally for directional running states.
- Adds vertical motion for jumping and subtle bobbing for stationary states.
- Includes a playback speed slider from 0.25x to 2.0x.

### 4. Widgets
- Provides a WidgetKit extension named Codex Pet.
- Supports Home Screen small and medium widgets, plus Lock Screen circular and rectangular accessory widgets.
- Lets people configure the widget's bundled pet and pose from the widget edit sheet.
- Renders a static representative frame for the selected pose because WidgetKit widgets are snapshot-driven rather than continuous animation surfaces.

### 5. Web App
- Provides a static web app under `Experiments/CodexPet/Web/`.
- Uses the same bundled Mofu Monkey and Mofu Monkey Dot sprite atlases as PNG assets.
- Animates the pet by updating CSS sprite background positions from the 8 x 9 Codex pet atlas.
- Detects transparent atlas cells in a canvas pass and excludes blank frames while keeping each visible frame's full 192 x 208 cell registration.
- Supports pet switching, pose switching, and playback speed control in the browser.
- Includes a web app manifest and app icons so the page can be installed as a standalone browser app where supported.

## Current Constraints
- The first version bundles known local pet assets instead of importing arbitrary pet packages from Files.
- The app does not read Codex Desktop's <code>~/.codex/pets</code> directory at runtime.
- The app is local/simulator-focused and is not configured for App Store Connect deployment yet.
- The widget does not play continuous pet animation; it displays a stable frame from the selected atlas row.
- The web app ships as a static artifact and has been manually deployed to Cloudflare Pages with Wrangler; automated Pages deployment is not configured yet.

---

# Safari Reactor - Product Specification

## Overview

Safari Reactor is an iPhone/iPad container app for a Safari Web Extension that experiments with Language Reactor-style learning tools on Netflix playback pages.

## Core Features

### 1. Safari Web Extension
- Injects into `https://www.netflix.com/watch/*`.
- Also injects into `localhost` and `127.0.0.1` pages for local development with a mock player.
- Displays a floating overlay above the page without entering full screen.
- Detects visible subtitle text from Netflix-like timed text containers or a development `[data-sr-subtitle]` element, including multi-line subtitles split across separate DOM nodes.
- Captures detected subtitle cues into an in-memory transcript list with timestamps.
- Allows tapping a transcript cue to seek back to that cue.
- Provides first-milestone playback actions:
  - Back 5 seconds
  - Play/pause
  - Repeat from the start time of the current detected subtitle
  - Cycle playback speed through 0.75x, 1.0x, 1.25x, and 1.5x
- Keeps the overlay enabled by default and does not expose a toolbar popup in the first milestone, avoiding Safari's extension popover path on iPad while playback behavior is being validated.

### 2. Container App
- Shows setup instructions for enabling the extension in Settings > Safari > Extensions.
- Explains that the first milestone targets the normal Safari player, not full-screen playback.
- Summarizes the current target page, milestone, and default overlay behavior.

### 3. Development Mock
- Includes `Experiments/SafariReactor/Development/mock-player.html` as a local Netflix-like fixture.
- The mock page reuses the production content script and stylesheet so overlay, subtitle detection, and playback controls can be developed before real Netflix/Safari verification.

## Constraints
- The extension does not download, export, or persist Netflix subtitle files.
- Transcript capture is currently derived from observed page subtitles; direct Netflix subtitle payload extraction is a later milestone.
- The first milestone keeps Netflix-specific behavior in the content script selector adapter and keeps learning overlay behavior site-independent.
- Codex Desktop's in-app browser may not play Netflix DRM content, so real Netflix playback verification must happen in Safari on device or desktop Safari.

---

# Verse (YouTubeSubtitle) - Product Specification

## Overview

Verse (project name: YouTubeSubtitle) is a SwiftUI app for iPhone, iPad, and Mac that lets users play YouTube videos or imported audio and video files with synced subtitles, navigation tools, and on-device language assistance.

- Verse requires iOS 27 or iPadOS 27 or later on iPhone and iPad, and macOS 26 or later on Mac.
- On iPhone, the app interface supports portrait orientation only; landscape rotation is not supported.
- On iPad, the app supports all four orientations and Split View, Slide Over, and Stage Manager window sizes.
- On Mac, Verse is a native macOS app (not Mac Catalyst or "Designed for iPad") with resizable windows (minimum 480 × 600 pt), menu bar commands, and a Settings window.

### macOS command line

- The optional [verse client](../Apps/Verse/ios/CLI/AGENTS.md) creates a private folder with `verse init`. Settings → Command Line → Connect CLI Folder… grants local writers access to read and modify the active library, including cross-device deletion. Verse remembers this folder per library and environment until Disconnect. No network listener or separate iCloud login is required.
- The app serializes requests. Unclaimed requests expire after 30 seconds. The client returns JSON for listing, title and subtitle search, playlist creation and membership, item renaming, Study imports, batch changes and iCloud status. A single-item deletion requires explicit confirmation and is excluded from batch operations.
- Study imports pair M4A with SRT and group by level and optionally speaker. Repeated clip IDs reuse items, preserving edited subtitles. Dry runs validate without library writes. A runtime failure can leave completed changes in place. Sync with --wait reports success only when the transport is available and both queues are empty.

### Target Users
- Language learners (English, Japanese, and other subtitle languages)
- Students watching educational content
- Viewers who prefer reading along with video

## Core Features

### 1. Video Playback

#### 1.1 Video Sources
- Play YouTube videos by URL (watch, youtu.be, shorts, etc.)
- In-app YouTube browser with "Open with Subtitles" action
- Import one or more audio or video files from Files (multi-select supported) or by dropping them onto the Home screen
  - Drops are accepted anywhere on Home (the empty state or the Playlists / History list) on iPad and Mac, and on iPhone through cross-app drag; the Player and Playlist screens do not accept drops
  - Only audio and video files are accepted; drops are refused while an import is in progress and, on iPhone and iPad, while Edit mode is active
  - Validate that each selected file contains playable audio or video
  - Copy each imported file into the app-managed library for persistent access and private iCloud transfer
  - Each imported file becomes its own history item; a batch is inserted at the top sorted alphabetically by filename (locale-aware), regardless of selection order
  - Importing a single file opens it in the local player; importing multiple files stays on the Home list
  - Files that fail validation or copying are skipped; one alert lists each failed file name with its reason while the remaining files still import
  - Show dedicated waveform artwork for audio-only files
  - When iCloud replaces an open import, stop the old session and open the updated file, even at the same path. The old A–B points are cleared. Receiving the same bytes again keeps the current session.
- Local playback when a video has been downloaded (feature-flagged)
- Background audio for local media (downloaded videos and imported audio/video files) on iPhone and iPad:
  - Audio continues when the app moves to the background or the screen is locked
  - Local playback becomes the device's primary audio (takes over other apps' audio); leaving the player releases the audio session so other apps can resume
  - Lock Screen / Control Center shows Now Playing info (title, author, thumbnail artwork; waveform-less audio imports show as audio type)
  - Remote commands: play/pause, skip backward/forward 10 seconds, and scrubbing from the system player
  - YouTube streaming is excluded: it pauses when the app leaves the foreground and mixes with other apps' audio while in the foreground
- On Mac, every source plays alongside other apps' audio (macOS has no audio session). Local media keeps playing in the background with Now Playing info and media-key / Now Playing menu controls; YouTube pauses when its window is minimized or the app is hidden

#### 1.2 Playback Controls
- Play/pause, time display, and scrubber
- Playback speed: 0.5x to 2.0x (0.25 increments)
- Seek buttons with configurable modes:
  - Seconds jump (3, 5, 10, 15, 30)
  - Subtitle-based jump (current / next)
- Step Mode:
  - Toggle via play/pause context menu
  - Auto-pauses at each subtitle cue end
  - Outline play/pause icons in step mode, filled icons in normal mode
- Loop control:
  - With looping on, play through the last sample before returning to the beginning at the selected speed. Pausing or seeking near the end does not start another pass.
  - With both A and B set, return to A at B, including when B is the media end. Resume if looping is on, or stay paused at A if it is off. Local playback uses B as its playback end time.
- A-B repeat:
  - Set A/B from subtitle menu or repeat setup UI
  - Ring slider controls for precise A/B times (0.25-second steps)
  - On Mac, Earlier / Later buttons adjust a set point by 0.25 seconds and repeat while held
- Collapse/expand player to focus on subtitles
- Resume playback from last saved position
  - Auto-saves position every 30 seconds during playback
  - Saves when app goes to background
  - Saves when leaving the player screen
  - Saving the position of an import preserves its recorded duration. The player can supply a duration if the import has none.

### 2. Subtitles

#### 2.1 Retrieval and Caching
- Subtitles are saved as a separate document per history item and synchronized through private iCloud assets
- Imported subtitles are saved before replacing the visible transcript; exports are derived from that saved document
- Incoming subtitle updates refresh the open player. An asynchronous transcription result cannot replace a newer local or remote revision
- While a known transcript or imported original is awaiting its iCloud asset, the player shows a waiting state instead of generating replacement content
- Auto-generate subtitles on load with on-device transcription when enabled and no suitable cached subtitles exist; a transcript that has been manually chunk-edited is never replaced automatically
- On-device transcription (SpeechAnalyzer) can enhance cached/imported subtitles with word timing data
- Before automatically transcribing an import, Verse checks for incoming iCloud changes and reads the transcript again. A result for an older media file or transcript is discarded if either changes during transcription.
- Manual subtitle import from files (SRT and WebVTT)

#### 2.2 Display
- List of cues with timestamps
- The player toolbar's caption button switches between Hide Subtitles (filled caption bubble) and Show Subtitles (outlined caption bubble). Subtitles are shown when opening a player.
- Hiding the reader makes room for the video or audio artwork and reveals the player if it was collapsed. Playback, subtitle-based controls, search, and bookmarks still work. Showing the reader again follows the current cue if tracking is enabled.
- Subtitles fade out over a short distance just outside the top and bottom of the list, so the fades never cover a cue inside it
- Current cue highlight
- Word-level highlight when timing data is available (transcription)

#### 2.3 Navigation and Tracking
- Tap timestamp to seek
- Auto-scroll tracking enabled by default
- Tracking toggle (arrow-up-left icon):
  - Auto-disables on manual scroll, text selection, or opening a row's swipe actions
  - Tap to re-enable and jump to current cue
- Jumping from search results or the bookmark list re-enables tracking so the subtitle display follows the new position

#### 2.4 Subtitle Actions
- On iPhone and iPad, swipe a subtitle row for quick actions. A full swipe runs the first action on that side. Opening the actions stops auto-tracking so the row stays in place; it stays off until tracking is turned on again.
  - Leading edge: **Translate** (blue), then **Bookmark** or **Remove Bookmark** (orange)
  - Trailing edge: **Ask ChatGPT** (purple)
- The row menu also offers Translate, Bookmark and Ask ChatGPT on every platform. By default, Ask ChatGPT opens the default browser with the explanation prompt pre-filled in a temporary chat (surrounding cues included as context).
- On iOS and macOS, including Release builds, enable **Settings → ChatGPT → Explain Subtitles in Verse** to open the explanation sheet from the player's Ask ChatGPT actions. The sheet previews the target and context, connects a ChatGPT account, and offers the account's available models. **Explain** sends the subtitle and context to OpenAI and streams the answer in the sheet using the selected account's ChatGPT plan. **Cancel** stops an active request. **Open in ChatGPT** opens the existing temporary chat. **Sign Out** clears the selected account's local authorization and attempts to revoke it with OpenAI.
  - **Ask ChatGPT** shows the selected subtitle on a rounded white or charcoal surface. Expand **Subtitle context** when the surrounding text differs. Before a response arrives, the sheet explains what Verse sends and links to the OpenAI Privacy Policy.
  - The account menu in the header switches accounts and offers **Add Account** and **Sign Out**. The footer keeps the model picker and **Open in ChatGPT** available alongside the current action, such as **Continue with ChatGPT**, **Explain**, **Cancel**, or **Explain Again**. Actions stack on narrow screens.
  - The response separates **Translation** and **Explanation** with headings and gives the translation larger type. An **Input** section that repeats the subtitle is omitted. Other text remains selectable, including responses without the expected headings.
  - If OpenAI returns the complete answer at once, Verse displays it in the same sheet without resending the request. If the stream ends before OpenAI confirms completion, Verse warns that any partial answer is unconfirmed.
  - On iOS, sign-in opens a Safari view over the explanation sheet. Safari's **Done** cancels sign-in. Verse dismisses the Safari view when the sign-in attempt finishes.
  - ChatGPT account selection and sign-in status update in every open explanation sheet. Switching accounts or losing plan access clears the previous answer and model list.
  - If a refreshed ID token is rejected, the account offers **Sign In Again**. If the signing key is unavailable, Verse retries verification on the next request.
  - If Verse cannot load the account session, **Retry** attempts to reopen it.
- Context menu per cue:
  - Bookmark / Remove Bookmark
  - Copy
  - Ask ChatGPT
  - Translate
  - Set as A (start) / B (end)
  - Merge with Previous / Merge with Next under Edit Chunk; the unavailable direction is disabled on the first or last cue
- Select directly in the playback pane. Row controls, bookmarks and timed highlights stay visible. Playback continues and auto-tracking stops when a selection begins.
  - On iPhone and iPad, tap a word to select it. Long-press and drag across cues or adjust the selection handles. Tap empty space or swipe a row to clear the selection.
  - On Mac, drag across cues or double-click a word. Use the context menu or Command-C to copy.
  - Copy preserves one newline between cues. Selection includes only subtitle text.
  - Across multiple cues, **Ask ChatGPT** uses the exact selected text including line breaks, with the full intersected cues as context. **Split Here** is unavailable.
  - Within a single cue, **Ask ChatGPT** uses the selected words with the full cue as context. **Split Here** appears for an internal selection and starts the new lower cue at the first selected word. Both actions expand partial words to word boundaries.
- Chunk edits are persisted with the history item and immediately become the cue sequence used by current-cue tracking, subtitle seeking, Step Mode, search, and export
  - Merging spans the upper cue's start through the lower cue's end and retains word timings only when both cues contain timing data
  - Splitting a timed cue uses the selected word's exact start time and preserves timings on both halves
  - Splitting a cue without word timings estimates the boundary proportionally from the selected text position within the cue
  - Existing cue identities remain stable where possible; SRT export always emits sequential numbers from the edited display order
  - A manually edited transcript is marked in its cached JSON; explicitly starting transcription shows a destructive-replacement confirmation

#### 2.5 Subtitle Management
- Export subtitles in selected format (SRT and WebVTT). A failed export shows an “Export Failed” alert with the localized error and keeps the export sheet open for retry
- Share YouTube URL from player menu
- If local file exists:
  - Switch playback source (YouTube / Local)
  - Transcribe audio to subtitles
  - Delete local video

#### 2.6 Subtitle Bookmarks
- Use Bookmark or Remove Bookmark in the row menu, or the leading swipe action on iPhone and iPad, to toggle a subtitle bookmark
- Bookmarked rows show a small filled bookmark icon on the leading seek area
- Bookmarks store a snapshot of the cue's text and time range, so they survive transcript regeneration; a row is considered bookmarked when the cue's time range contains the bookmarked range's midpoint (robust to re-transcription shifting cue timings)
- After a chunk edit, each bookmark follows the resulting cue that contains its prior temporal midpoint; bookmarks that collapse onto the same merged cue are deduplicated
- Bookmark list (bookmark icon in the player toolbar) opens a medium/large-detent sheet:
  - Rows show a timestamp pill and the bookmarked text, sorted by time
  - Tap to seek playback to the cue's start and dismiss the sheet
  - Swipe to delete
  - Empty state explains how to add bookmarks (row menu or swipe on iPhone and iPad; row menu or ⌘D on Mac)
- Bookmarks are stored per video (SwiftData) and deleted together with the history item

#### 2.7 Subtitle Search
- Search sheet (magnifying-glass icon in the player toolbar; disabled while no subtitles are loaded)
- Custom search field at the top, auto-focused on open, with a clear (x) button
- Locale-aware, case- and diacritic-insensitive full-text matching over the current transcript's cues
- Result rows show a timestamp pill and the cue text with every query match highlighted (bold, accent color)
- Section header shows the match count ("N Matches")
- Tap a result to close the sheet and seek playback to the cue's start (tracking re-enabled)
- The query is retained while the player stays open, so reopening the sheet restores the previous results
- Empty states: prompt before typing; "no results" for unmatched queries; scrolling results dismisses the keyboard

### 3. Menus and Keyboard Shortcuts
- On iPad, commands appear in the menu bar and the hardware-keyboard shortcut overlay (hold Command); on Mac, in the menu bar
- File menu (Home):
  - Import Audio or Video… (⌘O)
  - Open YouTube URL… (⌘L)
  - Browse YouTube
- Playback menu (enabled while a player is open):
  - Play/Pause (Space), Step Mode (⌥Space)
  - Skip Back (←) / Skip Forward (→) — use the jump mode configured on the inner seek buttons next to Play/Pause
  - Replay Subtitle (⌘R), Previous Subtitle (⌘←), Next Subtitle (⌘→) — disabled without subtitles
  - Increase Speed (⇧.) / Decrease Speed (⇧,) — step through 0.5×–2.0× in 0.25 increments
  - Loop (⌥⌘L)
  - Hide Player / Show Player (⌥⌘P)
- Subtitles menu:
  - Hide Subtitles / Show Subtitles
  - Find in Subtitles… (⌘F), Follow Current Subtitle (⌘J), Bookmark Current Subtitle (⌘D) — disabled without subtitles
  - Show Bookmarks (⌥⌘B)
- On Mac, Space and ←/→ still reach Play/Pause and Skip while a subtitle text selection has focus; text fields (search, URL input) keep these keys for typing

### 4. AI and Language Tools
- Verse builds a versioned prompt for context-aware English explanations from ChatGPT
  - The `verse.explanation.v1` prompt preserves the selected Target, uses surrounding Context only to resolve its intended meaning, and adapts the explanation to a word, multiword expression, clause, sentence, or subtitle fragment
  - The prompt requests exactly the Markdown sections `Input`, `Translation`, and `Explanation`; Translation prefers one natural contextual rendering and may include an alternative only for material ambiguity or nuance
  - By default, opens in the default browser with `temporary-chat=true`. The ChatGPT app takes over when it is installed and handles the link as a temporary chat
  - The iOS and macOS [subtitle explanation sheet](#24-subtitle-actions) can stream explanations using the selected account's ChatGPT plan
- AI Response Language (Settings > Language): System / English / Japanese
  - The language the ChatGPT prompt asks for answers in
  - System (default) follows the device language
- System Translation for subtitle lines and words

### 5. History and Library

#### 5.1 Watch History
- Auto-saved on open
- YouTube entries are deduplicated by video ID (most recent kept); each imported file creates a separate entry
- No item limit
- Local storage (SwiftData)
- List display: thumbnail, title, author (when available), relative time
- Playback progress bar: red bar on thumbnail bottom showing watch progress
- Last played time updates on progress saves after playback. Opening a paused item leaves recency unchanged. Playback within the first five seconds counts toward recency and preserves the previous resume point.
- Sort options (via menu in top-left toolbar):
  - **Manual**: drag & drop custom ordering in edit mode
  - **Last Played**: sorted by most recently played videos (videos never played fall back to date added)
  - **Date Added**: sorted by when video was added to history (newest first)
- On Mac, the History list has no edit mode: click selects, Command-click and Shift-click extend the selection, double-click or Return opens an item, the Delete key deletes the selection (with confirmation), and the right-click menu offers Add to Playlist and Delete; in Manual sort, rows reorder by dragging
- Edit mode (iPhone and iPad):
  - Uses multi-selection controls instead of leading minus deletion controls
  - Supports Select All / Deselect All, adding the selection to a playlist, and confirmed batch deletion
  - Adding to a playlist keeps Edit mode and the selection active for another batch action
  - Leaving Edit mode clears the transient selection
  - In Manual sort, selected rows can also be reordered with drag handles
- Manual ordering:
  - Uses lexicographic string ordering for efficient reordering
  - New items are added to the top of the list
- Actions: tap to open, swipe to delete, batch Add to Playlist / delete in Edit mode, clear all (in Settings)

#### 5.2 Playlists
- First-class feature surfaced as a horizontal "Playlists" shelf at the top of the Home screen
  - Playlist cards show an orange list icon, name (up to 2 lines), and video count
  - Trailing dashed "New Playlist" card opens the create sheet
  - Tap a card to open the playlist; long-press for a context menu with Delete Playlist
- Create, rename, delete playlists
- Add one or more videos from history; existing playlist entries are skipped
  - Edit mode exposes a visible Add to Playlist action for the current selection
  - A selection-aware context menu acts on one row in normal mode or all selected rows in Edit mode
  - The playlist picker shows the selection count and marks playlists that already contain the complete selection
  - Newly added videos preserve their current History display order
- Reorder and remove entries; each entry's context menu also offers Remove from Playlist (on Mac, entries reorder by dragging)
- Video entries show playback progress bar on thumbnails
- Open videos from playlist view; the player pushes onto the same navigation stack (back returns to the playlist, then Home)

### 6. Downloads and Offline Playback (Feature-Flagged)
- Select an available resolution, highest first, with one best-bitrate compatible option per resolution
- Download either a progressive MP4 or separate H.264 MP4 video and AAC/M4A audio; separate tracks are combined into one MP4 without re-encoding
- Available resolutions depend on the video's formats; AV1/VP9-only adaptive qualities are not offered
- Show per-stage progress for video and audio downloads, then “Saving video...” while preparing the MP4; Cancel remains available through saving
- Publish a local video only after all transfers and MP4 preparation succeed; failure or cancellation removes temporary files and leaves the video undownloaded
- Interrupted jobs restart from their stored source URLs when the app reopens; expired or refused URLs fail with an error and can be retried from the quality picker
- On iPhone and iPad, downloads run as background tasks with Live Activity progress; on Mac, they run one at a time in a foreground queue
- Progress indicators in history and player
- Local playback with source switching
- Delete downloaded files
- UI hidden in Release builds; downloads still used internally for transcription
- A download the server refuses (non-2xx HTTP status) fails with "The server refused the download (HTTP <code>)" instead of saving the error page as media

### 7. External Integrations
- In-app YouTube browser (with iOS sign-in flow; the Mac browser has back, forward, and reload only)
- By default, Ask ChatGPT opens a temporary chat in the default browser (or the ChatGPT app via universal link)

### 8. Live Transcription (Experimental)
- Real-time microphone transcription (physical iPhone or iPad, or Mac)
- The display stays awake while recording
- Text selection shows an "Ask ChatGPT" item in the system edit menu
- Shareable session transcript
- Session history with detail view and export

### 9. Web App (Trial)
- A trial page under `Apps/Verse/web` shows the same library in a web browser. It is deployed as a trial at `https://verse-web.mu-2bd.workers.dev`, reading the production library. Sign-in, subtitles, and imported files were checked there with one real iCloud account. Writing was not, so the lines about it are provisional. An account with Advanced Data Protection cannot sign in: Apple refuses it in its own sign-in window
- The page reads the library with Apple's CloudKit JS after sign-in with the Apple Account of the app. It needs an API token of the container in its `config.js`; without one it shows a sample library that is not kept
- **History** lists the videos in the app's three orders (**Manual**, **Last Played**, **Date Added**; the choice is kept in that browser) with a thumbnail, title, author, age, and a bar for how far the video was played. A search field in the top bar filters by title and author
- The side list holds **History** and every playlist, most recently changed first. A playlist shows its videos in the app's order. The page cannot add, remove, or reorder videos or playlists
- The player uses YouTube's own embedded player for YouTube videos and the original file in iCloud for imported audio and video. It starts paused at the saved position
- Controls: previous line, back 3 seconds, play/pause, forward 3 seconds, next line, a position bar, a speed button that steps through 0.5x to 2x, **Loop** (on by default), **Repeat This** for the current line, and **Bookmark**. Space toggles playback; the left and right arrow keys move 3 seconds
- **Subtitles** shows the transcript from iCloud. The spoken line is highlighted and kept in the middle until the reader scrolls; **Follow** returns to it. A click on a line seeks to it. Lines with word timing light up word by word. **Search Subtitles** underlines the matching lines and shows "N Matches"; Return goes to the next match
- **Bookmarks** lists the bookmarks of the video with their time; a click seeks, and a remove button deletes one
- By default the page only reads. With writing turned on in `config.js` it saves the playback position (every 30 seconds while it moves, and when the video or the page is left; never in the first 5 seconds) and bookmarks, in the records and with the names that the app uses. It writes nothing for a video that is no longer in the library
- When iCloud ends the sign-in, or a sign-in does not finish, the page returns to the sign-in screen and says so. When the app deleted the video that is open, the next sync returns to the list. A file that cannot be loaded, and a place that cannot be saved, are named below the player
- A video without a transcript shows "No Subtitles". The page cannot transcribe, translate, explain, download, import, or edit subtitles
- The controls use the web components and values of mu-ui in the light or dark appearance of the system, with one blue accent

## Screen Layout

### Home (HomeView)
- Empty state with "Try Demo Video" (shown only when both history and playlists are empty)
- **Recently Played** appears first on iOS and Mac when playback records exist. A horizontal carousel shows the ten most recently played items, newest first, independently of History sorting. Each card shows a thumbnail or media icon, available progress, title and relative play time. Tap or click to open the player. The carousel hides during iOS editing.
- "Playlists" section: horizontal shelf of playlist cards plus a "New Playlist" card
- "History" section: list with thumbnails, metadata, and playback progress bars (hidden while history is empty)
- Toolbar: Sort menu (Manual/Last Played/Date Added), Edit, Settings; Edit mode replaces Settings with Select All / Deselect All
- Bottom bar: Add Media menu (Browse YouTube / Paste YouTube URL / Import Audio or Video); Edit mode replaces it with the selected count, Add to Playlist, and batch Delete actions
- On Mac, the window toolbar holds the Sort and Add Media menus; Settings opens from the app menu (⌘,), and there is no Edit button or bottom bar
- On Mac, the playback control panel sits 12 pt above the window's bottom edge and its buttons are drawn as plain glyphs, as on iOS
- On wide iPad windows, Recently Played, Playlists and History are centered in a readable column (760 pt); on Mac the list spans the window
- Navigation uses a single stack on all devices; selecting a history item pushes the player, selecting a playlist card pushes the playlist (no split view / detail pane)
- Edit mode: History rows use selection controls with no leading minus icons; Manual sort additionally shows drag handles
- Context menu: selection-aware Add to Playlist (one History row or the current multi-selection), Delete Playlist (playlist cards)
- Drop target: dropping audio or video files anywhere on Home imports them like Import Audio or Video (see 1.1)

### URL Input Sheet (URLInputSheet)
- URL field with live metadata preview
- On iOS/iPadOS, checks the pasteboard when the sheet appears, the app becomes active, or the pasteboard changes while the sheet is active. A copied HTTP(S) YouTube video URL fills only an empty, unfocused field; existing text and active typing are preserved.
- Pasteboard autofill supports watch, youtu.be, shorts, live, and embed video links, retaining share parameters. Non-YouTube links, non-video pages, and malformed video IDs are ignored. URL-pattern detection precedes content access; iOS may ask permission to paste from another app. Denying permission leaves manual entry and system Paste available.
- Each pasteboard change is checked once per sheet presentation, so clearing an autofilled URL does not immediately insert it again. Monitoring stops while the app is inactive or the sheet is dismissed; it never opens a video automatically. Native macOS keeps manual URL entry.
- "Open Video" primary action
- On iPad, sheet content is centered in a narrower form-width layout for easier scanning
- On Mac, the sheet is at least 460 × 300 pt

### YouTube Browser (YouTubeWebView)
- Web view with back/forward/reload
- iOS sign-in action
- On iPad and Mac, the browser sheet uses the larger page size
- "Open with Subtitles" overlay on watch/shorts pages

### Player (PlayerView)
- Video player at top (YouTube or imported/downloaded local video); imported audio shows waveform artwork
- Collapsible player area
- Subtitle list with tracking toggle
- Playback controls: scrubber, speed, seek, loop, A-B setup
- Toolbar: subtitle search, bookmarks, subtitle management, on-device transcribe, download (if enabled)
- On iPad and Mac, the player, subtitle reader, and controls stay centered within a readable-width column
- The player's height is capped at the larger of (space above the controls − 280 pt) and 40% of that space, so landscape iPad and short Mac windows keep room for the subtitle reader
- On Mac, the window title is the media title

### Settings (SettingsView)
- iCloud Library: transport status, pending changes and media transfers, error details, and Sync Now. Available means transport is available, not that another device has converged
- When a batch fails, Settings shows available per-record errors grouped by record type, operation, category and message. Error text can be selected. Sync Now is hidden while account confirmation or sign-in is required.
- On iPad and iPad apps running on Mac, the Settings sheet uses page sizing with scrollable content and vertical margins.
- After an Apple Account change, synchronization stays paused until the user explicitly chooses Keep Library and Use This Account. This retains local data and allows pending changes to be sent to the current account; signing out keeps the library available offline
- Language: AI Response Language picker (System / English / Japanese)
- Data: Clear History (with confirmation dialog)
- On iPhone and iPad, Settings is a sheet from Home; on Mac, it is the app's Settings window
- Experimental: Live Transcription
- Debug-only feature flags

## UI/UX Specifications

### Visuals
- Accent color used for current subtitle and word highlights
- Tracking toggle: filled icon when enabled, outlined when disabled
- Subtitle row timestamp pill for quick seek
- The last-opened history row uses a tinted rounded highlight

### Interactions
- Auto-tracking stops on manual scroll, selection, or a row swipe
- Context menus for subtitle actions and step mode
- Sheets use medium/large detents on iOS; on iPad and Mac, list sheets (bookmarks, search, downloads, add to playlist, transcription history) use form size
- On Mac, the subtitle search and bookmark sheets have a Done button (Escape also closes them), since Mac sheets cannot be swiped away
- Selecting a history item pushes the player onto the navigation stack with a zoom transition from the tapped thumbnail

## Data and Storage
- Personal synchronization across the user's iPhone, iPad, and Mac through the private database of `iCloud.app.muukii.verse`, in one `VerseLibrary-v1` zone. No CKShare, shared database, or Tinycurve domain data
- `VerseLibrary` owns models, authored commands, assets, and runtime composition; it reuses `CloudKitData` / `CloudKitDataStack` without a second sync engine. SwiftData's built-in CloudKit mirroring is disabled
- History metadata/manual ordering, playlists/entries, subtitle bookmarks, saved live-transcription sessions/entries, transcripts, playback position, and imported media originals are synchronized. Transcript and playback records are independent of video metadata
- Download jobs, progress, temporary stream URLs, local paths, and YouTube media caches remain device-local
- Authored content changes and their durable outbox entries commit in one transaction, including explicit deletion intents for child records. Offline changes remain queued across restarts
- Reopening a YouTube video updates its deterministic content identity in place and preserves playlists, bookmarks, subtitles, and local downloads
- Imported originals and transcript JSON use package-owned CKAsset staging/retry. Removing a downloaded YouTube cache does not remove content on other devices; deleting history removes its synchronized children and imported original remotely
- Manual ordering uses stable identity as a tie-breaker when devices independently choose the same position. Concurrent changes to the same record use the shared stack's local-pending-wins policy; there is no field-level or collaborative transcript merge
- CloudKit starts at launch, refreshes on foreground activation/notifications, and can be refreshed from Settings. iCloud availability is independent of offline local editing
- Storage starts fresh inside the default container. Development and Production have separate local stores. A failure opening the new store displays Library Unavailable and never automatically deletes the store
- The library keeps completed YouTube downloads in `Downloads` and imported originals in `Media` under the container’s environment directory
- Imported Files URLs are used only while copying; persistent playback uses the app-managed copy
- Dropped files are staged as a temporary copy, copied into the versioned library's Media directory like Files imports, and the staged copy is then removed; the original file is never modified
- Subtitle import/export via Files
- The trial web page (`Apps/Verse/web`) reads the same zone through CloudKit Web Services. It keeps no copy of the library; a sign-in is remembered by CloudKit JS in a cookie of the page for up to two weeks. It never replaces a whole record, so fields and assets that it does not send stay as they are
- Provisioning must enable this container, CloudKit and Push Notifications for the Verse bundle on both platforms. Production schema deployment, signed device-to-device transfers, account changes, background pushes, quotas, and large-media behavior require live Apple-account verification before shipping

## Limitations
- Channel/author names may be unavailable (metadata limitation)
- No subtitle language selector yet
- Download UI disabled in Release builds
- On-device and live transcription require a physical iPhone or iPad, or a Mac
- Explanations require an internet connection. In-app explanations require a connected ChatGPT account with plan access.

## Future Enhancements
- Subtitle language selection and multi-language support
- Subtitle filtering
- Improved channel/author metadata
- Dedicated subtitle library management
- Mac YouTube sign-in

---

# HearAugment - Product Specification

## Overview

HearAugment is a SwiftUI iPhone and iPad audio AR prototype inspired by real-time environmental sound filtering apps. It listens through the device microphone, processes the live signal with editable effect chains, and plays the result through the current headphone route. Headphones and AirPods are playback-only routes; their microphones are not used for capture.

## Core Features

### 1. Live Listening
- Checks microphone permission on launch and asks for access only when the user starts live listening for the first time.
- Shows explicit pending, requesting, denied, and granted microphone states. If access is denied, the primary Start control changes to **Open Settings** and the app re-checks permission when it becomes active again after the user returns from Settings.
- Uses `AVAudioEngine` for audio-session hosting, microphone tap input, and output.
- Microphone frames are passed through an Objective-C++ bridge into a C++ low-level float ring buffer and rendered by `AVAudioSourceNode`.
- The render callback runs a custom C++ sample-by-sample serial effect chain instead of standard EQ, delay, reverb, or dynamics Audio Units.
- The C++ ring buffer uses a single-producer/single-consumer atomic index design so the steady-state render path avoids mutex locking.
- The C++ input ring keeps about 2.5 seconds of microphone frames as underrun protection; this capacity is separate from the low-latency input tap buffer.
- The source node renders a stereo float format so mono microphone input can feed stereo processors such as panning, ping-pong delay, stereo reverb, and width effects.
- Shows current listening state, elapsed listening time, selected chain, enabled effect count, and any audio-session errors.
- Continues live listening when the app moves to the background or the screen is locked, declared via the `audio` `UIBackgroundModes` capability so the engine and microphone remain active.
- Recovers from audio-session interruptions (phone calls, Siri, alarms, other audio apps grabbing the session): when the interruption ends and the system grants resumption, listening restarts automatically if the user had not manually stopped it.
- Requires a headphone-style output route before live listening starts. If AirPods, headphones, USB audio, or another accepted headphone route disappears during listening, the app stops the engine and asks the user to reconnect headphones before starting again.
- Below the Start/Stop control, a **Bypass** toggle disables every effect at once for an instant dry reference, and a **Hold to Compare** button momentarily flips the bypass state while pressed and restores it on release. Both controls are only active while listening.

### 2. Serial Effect Chains
- Provides built-in chain presets such as Clean Leveler, Focus Stack, Wide Room, Tape Accelerator, Reverse Bloom, Mod Lab, Lo-Fi Tunnel, Motion Field, Divergence Bloom, Gravity Tail, and Tape Riser.
- Each preset is a serial list of effect nodes. Users can add nodes, remove nodes, enable or disable nodes, and reorder nodes by dragging the row handle to change the processing order.
- Each effect row is collapsed by default and shows a drag handle, icon, name, **Solo** button, **Mute** toggle, and an expand chevron. Tapping the row title or the chevron expands the row to reveal Amount / Parameter A / Parameter B sliders and a Remove button. Expansion state is per-session and is cleared when a preset is selected.
- The Solo headphones button on each row temporarily isolates one or more effects: while any effects are soloed, only those effects are audible regardless of their Mute state. A "Solo: N / Clear" banner appears at the top of the chain panel while solo is active, and selecting a preset or removing a soloed node clears the solo state. Solo state is not persisted.
- The effect library includes high pass, low pass, tilt EQ, presence EQ, compressor, noise gate, soft clip, wave folder, bit crusher, tremolo, ring mod, panner, auto pan, vibrato, chorus, flanger, phaser, slap delay, accelerating delay, tape riser delay, stereo delay, ping-pong delay, reverse grains, room reverb, stereo reverb, shimmer, comb resonator, space widener, binaural beat, long bloom, and converge bloom.
- Reverb is implemented in C++ with feedback comb filters and all-pass diffusion. Stereo reverb uses separate left/right tanks with cross-feed and width processing.
- Long Bloom uses a longer C++ feedback-comb and all-pass tank to make tails continue for several seconds before decaying.
- Converge Bloom opens the tail into a wide stereo side field while residual energy is strong, then progressively collapses it back toward the center as the tail fades.
- Accelerating Delay uses a geometric multi-tap echo pattern where later taps are closer together, making repeats feel faster over time.
- Tape Riser Delay behaves like a tape delay with discrete long-spaced echoes whose repeat interval multiplies down toward a short target; each repeat raises its delay-line read speed above realtime, so the echoes accelerate and audibly rise in pitch as they converge.
- Binaural Beat adds independent left and right sine carriers whose frequencies are separated by the Beat parameter. It is a stereo/headphone effect: Amount controls tone level, Carrier controls the center frequency, and Beat controls the left/right frequency difference.
- Reverse uses double-buffered C++ reverse grains and can smear the reversed signal with an additional delay line.
- Chain and parameter changes apply immediately while listening.
- The Chain Intensity slider scales every node's amount before the chain is sent to C++.
- Output slider controls the engine's main mixer output level.

### 3. Buffer Control
- The Buffer panel lets users choose the requested microphone tap buffer size before starting live listening.
- Available buffer sizes are 128, 256, 512, and 1024 frames.
- 256 frames is the default balanced setting, matching the original input tap behavior.
- Larger buffers request longer `AVAudioSession` I/O durations and can improve stability for heavy chains at the cost of additional latency.
- The selected buffer size is stored in `UserDefaults` and reused on the next launch.
- Buffer size changes are disabled while listening is active because the input tap and audio session must be recreated to apply them.

### 4. Custom Presets
- The Effect Chain panel includes a preset name field and Save button.
- Saving stores the current chain as a custom preset in `UserDefaults`.
- Custom presets appear alongside built-in presets and can be selected later.
- Custom presets can be deleted from the preset card context menu.

### 5. Audio Route
- Uses the on-device built-in microphone as the capture device. AirPods, Bluetooth HFP microphones, wired headset microphones, USB microphones, and other external inputs are not selected for HearAugment capture.
- Shows the device microphone as the selected microphone while listening is stopped.
- Shows selected input, active input route, captured channel layout (Mono / Stereo / N ch), and output route.
- Enables Bluetooth A2DP output routing on the audio session but does not enable Bluetooth HFP input, so supported AirPods/headphones can be used for playback without becoming the microphone.
- For the device microphone, the app requests a stereo capture path: it picks a data source whose supported polar patterns include `.stereo`, sets that polar pattern, sets the input orientation to portrait, and asks the session for two preferred input channels. Devices that do not support stereo capture silently fall back to whatever channel layout they natively provide; the engine handles a mono return by mirroring the single channel to both stereo output channels.
- Warns when headphones or AirPods are not connected to reduce feedback risk.

### 6. Hearing Safety
- The UI states that users should start with low device volume.
- The app is presented as a creative audio AR prototype, not a medical hearing device.

## Limitations
- No recording, session history, or cloud sync yet.
- The chain can contain up to 16 editable nodes in the UI and the C++ engine clamps incoming chains to 24 nodes.
- Final input/output routing is controlled by iOS and connected hardware.
- The app is not intended to diagnose, treat, or compensate for hearing loss.

---

# VoiceRecorder - Product Specification

## Overview

VoiceRecorder is a simple SwiftUI utility app for continuously streaming the selected microphone input through the current audio output with an adjustable delay and temporary live transcription. The app does not save clips, keep a recording history, or provide playback of captured files.

## Core Features

### 1. Microphone Selection
- Lists available audio input devices from `AVAudioSession`, including the device microphone, headset microphones, USB inputs, and Bluetooth HFP inputs such as AirPods when available.
- The selected input is used for live streaming.
- The app shows the selected input, active input route, and current output route.

### 2. Live Streaming
- Streams the selected microphone input through an `AVAudioEngine` graph.
- Centers the live monitor path to a mono stream before output, so single-sided or multi-channel microphone input is heard from both ears.
- No audio file is written to temporary or persistent storage.
- The streaming screen uses a single-page console layout with a large central start/stop button, elapsed streaming time, and a live bar-style input level meter.
- Streaming stops automatically when the app moves to the background.

### 3. Adjustable Delay
- Provides delayed live monitoring using `AVAudioUnitDelay`.
- Delay is adjustable from 0.15 seconds to 2.0 seconds.
- Delay changes are applied to the active live stream.
- The delayed signal is sent to the current headphone output route; the UI warns the user when headphones or AirPods are not connected to avoid feedback.

### 4. Temporary Live Transcription
- Uses Apple's SpeechAnalyzer/SpeechTranscriber APIs to transcribe the live microphone stream when speech recognition is available on the device.
- Transcribed text is displayed only as temporary on-screen captions and is not persisted.
- Caption items expire automatically after a short lifetime, so older text disappears first.
- Expiring captions visually dissolve with a Metal shader that breaks the text into drifting smoke-like particles before removal.

## Screen Layout
- The app presents one primary page centered around a studio-console surface.
- The page header shows the app name and a concise live-streaming tagline.
- The console shows current status, output route, streaming controls, temporary live captions, microphone input details, and delay controls in a single vertical flow separated by dividers.
- Error, permission, and headphone-feedback warnings appear as compact tinted banners above or inside the console.

## Limitations
- The app does not retain recordings and does not offer playback history.
- Live transcription depends on SpeechAnalyzer availability, supported locale, and installed speech assets.
- AirPods microphone selection depends on iOS exposing the Bluetooth HFP input route.
- iOS controls the final output route; the app displays the route and encourages connecting headphones before streaming.

---

# AmbientLight (Dusklit) - Product Specification

## Overview

AmbientLight is a SwiftUI app for iPhone, iPad and Apple TV, displayed to users as Dusklit, that turns the screen into the light of the sky above the observer right now. It shows no picture of the sun, the moon or a landscape, only the direction, amount and color of their light.

The light is the same on all of them. What surrounds it is described for iPhone and iPad first; **Apple TV** has a section of its own.

## Core Features

### Ambient Display
- Shows one abstract light in one of two forms, **Border** or **Sides**, held by
  one of two frames, **Full Screen** or **Capsule**. There are no other scenes
  and no tuning controls.
- **Full Screen** (the default) fills the whole display to its very edges, in
  every orientation.
- **Capsule** holds the light in one large, centered capsule on black, clear of
  the safe area. It stands upright, and lies down where the display is at least
  one and a half times as wide as it is tall.
- Uses SwiftUI stitchable Metal shaders for GPU-rendered effects.
- The colors are Display P3, in the app and in its widget. Where a display only
  covers sRGB, they appear as deep as it allows.
- On an HDR display the brightest parts of daylight rise above standard white, up
  to four times it and never above what the display can show at that moment. The
  shadows stay as they are. The boost fades out during twilight, so the night
  stays as dim as on a standard display.
- Hides the status bar and forces dark appearance for an uninterrupted light surface.
- Disables the device idle timer while the app is active so the light remains on; idle timer behavior is restored when the app becomes inactive or enters the background.

### Light of the Sky
- The light follows the real sky for the observer's latitude, longitude and the
  current time, or the time chosen on the ruler, and keeps changing while it is shown.
- **Border** (the default): one wide, soft border between light and shadow
  crosses the frame. In an evening with a low sun it opens wider, so that several
  colors lie over each other in it.
- **Sides**: light enters from the sides of the frame that face the sun or the
  moon, and shadow lies away from them. In a capsule, the whole rounded rim gives
  light, each stretch by the way it faces.
- **Direction**: the light comes from where the sun stands: from one side in the
  morning, from above at midday and from the other side in the evening. In the
  northern hemisphere it moves left to right; in the southern hemisphere, right
  to left. After sunset it lingers low, and moonlight comes from the side the
  moon itself is lit on.
- **Amount**: the higher the sun, the more of the frame is lit. At night the
  moon's lit share sets the amount. A full moon leaves no shadow, and a night
  without a moon is almost dark.
- **Color**: five blended colors follow the height of the sun, and mornings have
  colors of their own. A morning goes from navy through clear blue and sky blue to
  rose and cream, its shadow blue all the way. An evening lays gold over blue, with
  a pale glow between them. As the sun sets, the light sinks from gold through
  orange to red, and the gold in front of it stays the brightest. Rose and violet
  pass briefly just before the blue hour. The two meet in the cream and pale blue
  of midday, and in the night, which turns to blue moonlight. A low moon is amber,
  so it gives way to the blue of a morning earlier than it takes over from an
  evening.
- The colors mix as lights do: where two of them overlap, their light adds up. On an
  HDR display each one is as bright there as on its own, so blue and gold meet in a
  whitish glow and not in gray.
- **Night**: the light dims after sunset so that it stays gentle in a dark room.
- **Motion**: the edge of the shadow bends and sways slowly in place, and its
  softness varies. On its own it never travels across the frame.
- Over that slow motion, the borders between colors flow like a thick liquid:
  broad lobes swell out of the light and draw back over about seven seconds, and
  what lies farther from the light follows later. The flow is irregular and does
  not visibly repeat. Only the borders move; the even parts of the light and its
  brightness stay still.
- The light rests while Dusklit is in the background. While only something of the
  system lies over it, such as Control Center, it goes on moving.
- **Another pattern every day**: the date decides how the light bends, sways and
  flows, so no day looks like the one before it, and no pattern ever returns. A day
  keeps its pattern through every launch, in the widget, and while the ruler shows
  another time. In the two minutes before midnight the edge calms down, and in the
  two minutes after it unfolds into the pattern of the new day.
- With **Reduce Motion** on, the sway, bending and flow stop. Without a finger on the
  light, only the real change of the sky remains, and that of the pattern at midnight.
- Sun positions are accurate to about 0.05° and moon positions to about 0.5°.

### Pulling the Light
- A finger that stays on the light calls the border between light and shadow to
  itself. To a finger in the shadow the border comes over from the light, and to a
  finger in the light it comes over from the shadow.
- The border is slow, like a thick liquid. It sets off a third of a second after the
  touch and arrives after about a second and a half. It trails a moving finger by
  about half a second and never runs past it. The farther away it is, the less it
  gives way, so a distant border comes only part of the way.
- When the finger leaves, the border stops following and takes about five seconds to
  go back to its own sway, without overshooting. Touching the light again meanwhile
  never makes it jump.
- Light and shadow behave like two liquids that do not mix. What comes to the finger
  is a round head, and the light around it comes along like a wide skirt. The border
  gets sharper than that of the light at rest, so the colors do not run into each other.
- While the finger moves sideways, the light behind the head trails it and bends. It
  catches up when the finger rests. There are no swirls.
- Several fingers pull at the same time. Heads that meet join into one.
- It works in both lights and frames, with the controls shown or hidden, and also
  with **Reduce Motion** on, because the light then moves only with the finger.
- A touch is either a tap or a pull. Shorter than a third of a second, it shows or
  hides the controls and leaves the light still. A longer one pulls the light and
  leaves the controls alone. Only when it slides down onto the sheet of the controls,
  the sheet goes along with it.
- Where there is hardly a border, as under a full moon, there is hardly anything to
  pull.
- Before **Continue** in the introduction, fingers do not move the light.
- The widget, the posters and the web app show the light as it is without a finger.

### Controls
- The controls are one system sheet in Liquid Glass, so the colors of the light
  show through it. The light behind is never dimmed and can still be tapped and pulled.
- The sheet has two heights and is resized by dragging. It opens low.
  - **Low**: only the light timer.
  - **Raised**: also the choices of light and frame.
- Two round buttons, **Share** and the gear **Settings**, sit in the navigation bar at
  the top trailing corner. They form and dissolve in place as the sheet comes and goes,
  and do not move or resize the light. While they are away, the light can be tapped up
  to the top.
- While the sheet is resized, each row fades in as it is uncovered and fades out
  as it is covered. The pictures of the light stay complete until they are gone.
- Both heights follow the content, including at larger text sizes. When the
  raised content does not fit the display, it scrolls. At accessibility
  text sizes **Light** and **Frame** stack, and so do the timer choices.
- On iPad, where the sheet floats clear of the Home indicator, the margin below
  its last row equals the one above its first.
- On an iPhone in landscape the sheet keeps both heights and does not cover the
  whole light.
- On iPhone Duo the light and the controls follow the display as it folds and
  unfolds. Half open, the system places the sheet on one side of the fold.

### Time of the Sky
- A vertical ruler of the hours in Liquid Glass stands at the trailing edge, as
  wide as the **Settings** button above it. It comes and goes with the controls
  and moves the light to another time.
- Dragging moves the hours under a fixed white line, which points at the time the
  light shows. Later is lower. The light trails softly behind and settles
  within a second after the ruler, so a quick move never makes it flash past. A
  quick swipe coasts. It moves by how much the light changes rather than by the
  clock, so a sunset passed quickly keeps its colors for longer than a night.
  Each quarter of an hour gives a light tap.
- The time stands beside the line, with **Yesterday** or **Tomorrow** when it is
  not today. The ruler reaches 24 hours to either side of the present.
- While the light shows another time, a **Now** button below the time glides back
  to the present. The ruler also comes to rest on the present when it stops close
  to it.
- A moved sky keeps running at the pace of the clock, and stays after the
  controls disappear. It is not stored: a new launch shows the present.
- The pictures of the light and the sky described in the settings follow the
  chosen time once the ruler rests.
- With VoiceOver the ruler is adjustable in steps of 30 minutes.
- In landscape the ruler is shorter, and the raised sheet covers the time beside
  it.

### Choosing the Light
- The raised controls hold two separate choices side by side: **Light**
  (**Border / Sides**) and **Frame** (**Full Screen / Capsule**). Changing one
  keeps the other. The current option of each is outlined in white.
- Each option is a small picture of the display with the light a tap on it leads
  to at the time of the sky: that option together with the current choice on the other side.
  Changing one side therefore cross-fades the pictures of the other.
- Tapping a picture cross-fades to that light. Both choices are remembered on
  the device for later launches.

### Location
- Dusklit asks for location while in use, with reduced accuracy, after the
  introduction is completed. It refreshes the place each time it becomes active.
- The place is rounded to 0.1° and stored only on the device, so the next launch
  shows the right sky at once. It is erased when location access is turned off.
- Without location, the longitude is estimated from the time zone and the
  latitude is set to 35° north, so times and hemisphere may be wrong. The
  settings say so and offer **Allow Location in Settings**.
- The settings show the place in use on a map that cannot be moved.
  A known place is a circle over the surrounding area, never a pin, labeled
  **Your approximate location**. An estimated place shows only that part of the
  world, without a mark, labeled **Place estimated from your time zone**.
- Apple Maps provides the map, which loads when the settings are opened.
  Until it loads, or without a connection, an empty map takes its place.

### Screen Brightness
- A vertical **Screen Brightness** slider in Liquid Glass stands at the leading
  edge, in the same size and at the same height as the ruler of the hours opposite.
  It comes and goes with the controls, shows the device's current screen
  brightness as a white fill that rises from the bottom, and changes it directly.
- The slider has no thumb. Dragging anywhere on it, up for brighter, changes the
  level by the distance of the drag, so touching it does not make the level jump.
  It moves like any system slider: flicked, it coasts to rest, and it can be caught
  on the way. Pulled past either end, the column stretches a little and springs back.
  It stays exactly where it is released, although iOS reports the brightness only
  in steps of 5%.
- Dusklit does not change the screen brightness until the slider is used.
  From then on it remembers the chosen level and applies it whenever the light
  is showing in the foreground, including on later launches.
- When Dusklit moves to the background or the light timer turns the light
  off, the device returns to the brightness it had before Dusklit changed
  it. Opening Control Center or another overlay does not restore it.
- A brightness change made outside the app while the light is showing, such as
  in Control Center, becomes Dusklit's remembered level.
- Using the slider keeps the controls visible; they hide again after the usual
  delay once the slider has come to rest.

### Interaction
- The light fills the window, while labels and controls respect its safe area in
  portrait and landscape, including the camera cutout and home indicator.
- A fresh installation opens with the last 24 hours of the sky, played over the
  whole display in 14 seconds. The date and, in large bold type, the time of day
  stand at the bottom left. The time steps by ten minutes while it passes quickly
  and ends at the exact present, without AM or PM in 12-hour regions. The day
  passes more slowly around sunrise and sunset. Tapping anywhere skips to the
  present. With Reduce Motion or VoiceOver on, the day is left out.
- The day comes to rest as the label of a work: the date, the large bold title
  **Your Sky,** with the current time, and **Light, changing with the sun and moon.
  Seen from where you are.** The time stays current. Why the location is needed
  is left to the location prompt that follows. A round glass button with
  an arrow, named **Continue** for assistive technologies, brings up the
  system's location prompt over the light, without the controls.
- After that, **Tap for brightness and timer** shows how to reach the controls.
  It leaves with the first tap or by itself after 12 seconds. With VoiceOver on, it
  stays until it is used.
- The introduction scrolls when its content does not fit the available height,
  keeping **Continue** reachable. The light behind its text is blurred and
  darkened, both fading out above it, and daylight stays within SDR white until
  the introduction has ended.
- During normal viewing, the controls disappear completely, along with the
  system's Home indicator. Tapping the display brings them up from the bottom, and
  they leave straight down.
- The ruler of the hours and the **Screen Brightness** slider blur in and out in place.
- They hide when the display is tapped, when the sheet is dragged down, or
  without use after 6 seconds when low and 15 seconds when raised.

### Poster
- **Share** opens the **Poster** sheet over the controls. It makes a poster of the light
  at the moment of the tap: the time shown, also one chosen on the ruler, and the chosen
  **Light**, **Border** or **Sides**. The poster stands still while the sheet is open.
  It has the pattern on the screen, also when the ruler shows another day.
  The frame does not apply, because each layout has its own.
- The poster comes in two formats for Instagram, chosen with the buttons **Story** and
  **Post** below it: **Story** (the default) is 9:16, **Post** is 4:5. A story keeps all
  type out of the top and bottom that Instagram covers with its own controls; only light
  and paper reach there.
- Twelve layouts lie side by side as large posters, each over its name. Swiping, or a tap
  on a neighbor at the edge, chooses the one in the middle, and the sheet opens at the
  last one chosen. They have black type on a sheet of warm gray paper:
  - **Plate** (the default): the time across the whole width, above the light as a print
    inside the margins.
  - **Corner**: the light runs off the lower right corner, its left edge in line with the
    time above it.
  - **Band**: the light from side to side, between a row of small type and the time.
  - **Hour**: a narrow slot of light hanging from the top. It stands further to the right
    the later the time, which is written under it, the hour above the minutes.
  - **Disc**: the light in one large circle low on the sheet, the sun's height or the
    moon's lit share as its title, and small type in the four corners around the circle.
  - **Half**: half a circle of light cut from the right side, with the number of the day as
    large as the circle leaves room for. Its paper takes on a little of the light's color.
  - **Horizon**: the time across the whole width, standing on a light that fills the
    lower part of the sheet, and the five colors of the light as swatches.
  - **Window**: the light seen only through the digits of the time, the hour above the
    minutes, with the swatches below.
  - **Spine**: the time reads upwards along a slab of light as tall as the sheet, with the
    swatches in the lower left corner.
  - **Slit**: the 24 hours of the day as narrow slits side by side. The hour of the moment
    is opened wide, and the time stands below it, as wide as the opening.
  - **Day**: the 24 hours of the day as circles from the top of the sheet to the bottom,
    with the moment on top of them and the time beside it, the hour above the minutes.
  - **Quarters**: the 24 hours in four rows of six. The row and the column of the moment
    are opened, the other hours are folded around it, and the time stands below the
    opening, as wide as it is.
- Like the faces of a watch, each layout can be set in one of three typefaces, all of them
  San Francisco: **Expanded** (wide and calm), **Compressed** (tall and heavy) and **Thin**
  (hairlines). The three buttons below the poster show the hour of the moment in each of
  them and set the layout in the middle; the other layouts keep theirs. At first Plate,
  Band, Hour, Horizon, Window and Spine are Compressed, Disc, Half and Day are Thin, and
  Corner, Slit and Quarters are Expanded.
- Large type takes its size from the layout: it fills its measure by getting wider or
  narrower, never by opening the space between the digits, so a time like 11:11 may end
  short of the margin. Only in Window do narrow digits move apart to the corners.
- Small type has one size per typeface. The day, the date and the sentence about the sun
  or the moon stand in the same columns, in two lines each, on every layout that has them
  in a row. Type at the right margin is set flush right.
- Switching the typeface, the format or the grain dissolves each poster that changes into
  the new one once, without the paper flashing in between.
- The **Grain** button lays a fine, colorless grain over the light, never over the paper
  or the type. It is on at first. The layout, the typeface of each layout, the format and
  the grain are remembered on the device.
- The time is always written in 24 hours and the date in English. **No.** is the day of
  the year. A poster never names the place, and its file carries no location.
- The app's light rises above standard white; a poster stays within standard dynamic
  range. It takes the light as it looks on an HDR display and compresses only its
  highlights, all three colors alike, so the glow where blue meets gold stays bright
  and keeps its hue.
- The share button at the top trailing corner opens the system's share sheet with a JPEG
  of 2160 × 3840 (Story) or 2160 × 2700 pixels (Post) in Display P3, named after the app,
  the date and the time. Saving it to Photos asks for permission to add, never to read.
  The poster is drawn on the device.
- On a device with Instagram, an **Instagram** button beside the share button opens
  Instagram's story editor with the poster, the same JPEG, as the background. It works for
  **Story** and is dimmed for **Post**. The poster travels over the pasteboard, in place of
  what was copied before; it stays on the device and expires after 5 minutes. iOS may ask
  whether Instagram may paste from Dusklit. Nothing is posted until the person does so in
  Instagram.
- In landscape the buttons stand beside the posters. The names of the layouts and
  the buttons stop growing at the largest standard text size and show larger when held
  down.
- VoiceOver reads the time, the date and the sun's height or the moon's lit share.

### Light Timer
- The raised controls offer 15-minute, 30-minute, and one-hour sessions.
- While a timer runs, the remaining time and **Stop Timer** take their place.
- When the timer reaches zero, the light is covered by a black resting
  screen, any open sheet closes, and Dusklit releases its idle-timer override so the device can sleep.
  Tapping **Light off** wakes the light and restores normal keep-awake behavior.

### Weather
- iPhone and iPad can show the next 24 hours of weather on the light. It is off until
  **Show Weather** is turned on in the settings. It never changes the light itself.
- **What it shows**: the temperature now in large, light digits with the condition
  beside it, and below them one white line that follows the temperature from now, at the
  dot on its left, for 24 hours. The line leaves out small ups and downs; the numbers are
  the forecast's own. The highest and the lowest temperature stand at the line where
  there is room.
- Rain hangs from the line as short strokes and snow as dots, longer the more falls in
  that hour. Less than 0.1 mm in an hour is left out. Open circles mark sunrise and
  sunset. Under the line stand only the times of **Now**, the first rain or snow, sunrise
  and sunset; one that would touch another is left out.
- It lies at the lower leading corner, at most 420 points wide, with the Apple Weather
  mark in the lower trailing corner. The text and the line are always white. At night
  they dim to 80%. Small text is faint over a bright morning.
- It appears once the controls are hidden, and gives way to them, to the introduction
  and to the resting screen of the timer.
- While the ruler shows a later time, the line starts there and **Now** becomes that
  time. For an earlier time there is no weather.
- Temperatures use the unit the person has chosen for the system, and times its clock.
  Text grows with the system's text size, less far on a phone on its side. VoiceOver reads
  the temperature, the condition, the range of the day and the first rain or snow, and for
  a later start also its time.
- **Source**: Apple Weather, asked once an hour while the light is on, for the place
  rounded to 0.1°. The last forecast is stored on the device and shown at once at the next
  launch. Without a connection it stays for up to 12 hours, then the weather disappears.
- Without a known place there is no weather, since an estimate could be far away. Nor is
  there any after a permission for one time has ended, until location is allowed again.
  Turning the weather or location off erases the stored forecast.
- The Apple TV version, the web version, the widget and posters show no weather.

### Widget
- **Sky Light** shows the light of the sky right now on the Home Screen, in the
  small, medium and large sizes. It fills the widget to its edges and carries no
  text. Tapping it opens Dusklit.
- The light has the same direction, amount and color as in the app, and the same
  pattern of the day. It follows the form chosen there, **Border** or **Sides**, and
  changes as soon as another is chosen. The frame does not apply, because a widget
  has its own.
- It uses the place Dusklit last knew. Without one, the sky is estimated from
  the time zone, as in the app. The widget itself never asks for location.
- A new light appears every ten minutes, also while Dusklit is not open. iOS may
  delay it to save power. Opening or leaving Dusklit brings the widget up to the
  present light.
- The picture is still and stays within standard dynamic range: widgets can
  neither run the light's motion nor its shader.
- On a tinted or clear Home Screen it loses its own colors. The light becomes a
  pale glow, and its dark parts turn into clear glass, so a dim night light is
  barely visible there.
- VoiceOver reads the sun's height or the moon's lit share.

### Settings
- The gear button opens the **Settings** sheet over the controls. It shows the
  map of the place in use, the sun's height or the moon's lit share, how location
  is used, **Show Weather**, **Weather Data Sources**, **Privacy Policy** and
  **Contact Support**.
- **Show Weather** says that Apple receives the approximate location for it, or, without
  a known place, that the weather needs one. **Weather Data Sources** opens Apple's page
  about where its weather comes from.
- The controls stay while the settings are open.
- The privacy link opens the app's published policy; the support action opens
  an email addressed to the public support contact. No message is sent automatically.
- Opening the settings preserves the running timer. **Done** or
  dismissing the sheet returns to the light controls.
- Preferences, including the chosen light, and the approximate place are stored on the device using UserDefaults, and the last weather forecast in the app's caches. The app bundles a
  privacy manifest declaring this use, no tracking, and no collected data.

### Apple TV
- The same app on an Apple TV shows the same light: the sky, the colors, the pattern of
  the day, the motion, HDR, **Border** and **Sides**, **Full Screen** and **Capsule**.
  It requires tvOS 26.1 and is used with the remote. It has run in the simulator, where
  every screen was used with the buttons of the remote, but not on an Apple TV yet. The
  lines about HDR and about swipes on the remote are provisional until then.
- There is no **Screen Brightness** slider, because an app cannot change the brightness
  of a television. There is no poster, no widget and no pulling of the light.
- **Showing the controls**: they appear at launch. While only the light is on, a click,
  a swipe or Play/Pause brings them up. Back hides them, and so do 10 seconds without
  use. Back on the light alone leaves the app. The controls stay while the ruler moves,
  while the settings are open and with VoiceOver on.
- **Time**: a horizontal ruler of the hours runs along the lower part of the display and
  has the focus first, marked by a white outline. Later is to the right. A swipe moves
  the hours under the fixed white line and coasts. The arrows of the remote step to the
  next quarter of an hour on the clock, and move on evenly while one is held. The present
  is a step of its own. The range, the way the light trails behind and VoiceOver's
  30-minute steps are those of the iPhone. After a swipe the ruler also comes to rest on
  the present when it stops close to it.
- The time stands above the ruler, with **Yesterday** or **Tomorrow** when it is not
  today. While the light shows another time, a **Now** button beside it glides back to
  the present. When Back hides the ruler during a step or on its way to the present, the
  light still gets there. A ruler that coasts after a swipe stops where it is once it has
  faded out.
- **Below the ruler**: **Timer** and its choices, or the remaining time and **Stop
  Timer**; then **Light** and **Frame**, which each name the option in use and go on to
  the other one with a click; then the gear. The light itself changes behind them, so
  there are no small pictures.
- **Timer**: at the end the display turns black and says **Light off** and **Click to
  wake**. The words fade away after 8 seconds, and come back for as long when the app is
  opened again. A click or Play/Pause wakes the light; a swipe does not. Until the timer
  ends the light keeps the screen saver and sleep away. From then on the Apple TV follows
  its own settings, which may start the screen saver.
- **Introduction**: the last day passes as on iPhone, and a click skips to the present.
  The label of the work follows with a **Continue** button, which brings up the location
  prompt. Then **Click the remote for time and timer** stays for up to 12 seconds, or
  with VoiceOver on until it is used. Daylight stays within SDR white until it leaves.
- **Settings** fill the display: the map, the sky and how location is used, **Allow
  Location in Settings** when it is off, the privacy policy as a code to scan with a
  phone, and the address of the support. An Apple TV opens neither web pages nor mail.
  **Done** returns to the controls. When the timer ends, the settings close.
- The chosen light and frame, the approximate place and whether the introduction was
  seen are stored on the Apple TV. They are not shared with an iPhone.
- The app icon has two layers of the same evening light. While the icon is moved with
  the thumb, the light glides over the shadow. The Top Shelf shows a wide picture of it.

### Web App
- The same light also runs in a web browser, as a page without an account or an
  installation, at <https://dusklit.mu-2bd.workers.dev>. Cloudflare Workers serves it. It
  is deployed by hand.
- The light is the app's: the sky, the colors of mornings and evenings, the pattern
  of the day, the motion, **Border** and **Sides**, **Full Screen** and **Capsule**.
  It stays within standard dynamic range. Where a browser cannot show Display P3,
  the colors appear in sRGB.
- The controls use the web components and values of mu-ui, Mu's design system, in its
  dark appearance. They lie on opaque dark surfaces with continuous corners, not on
  glass like in the app, and the only accent is white.
- The controls come and go together. A click or tap on the light, or any key, shows
  them. Another click, Escape, or 6 seconds without use (15 when raised) hides them.
  The pointer stays visible. The controls stay while the settings are open or while a
  control has the keyboard focus.
- The panel at the bottom holds the light timer. A click on its handle, or a pull,
  raises the pictures of the lights and frames. The choice is remembered.
- The ruler of the hours works as in the app, by scrolling, dragging, or with the
  arrow and Page keys. **Now** returns to the present. The moved time is not stored.
- There is no brightness slider, because a page cannot change the brightness of the
  display. A **Full screen** button takes its place in browsers that allow it.
- While the light is on, the page keeps the display awake where the browser allows it.
  At the end of the timer a black **Light off** screen releases it.
- The browser asks for location after **Begin**. The place is rounded to a tenth of a
  degree, kept only in that browser, and never sent. Without it the sky is estimated
  from the time zone. The settings name the place instead of showing a map, so that
  no map service learns it.
- With reduced motion the light rests and only follows the sky.
- A browser without WebGL 2 shows a message instead of the light.

## Platform and Integrations
- Target platforms: iPhone, iPad and Apple TV, with native full-screen layouts on each,
  and web browsers with WebGL 2.
- Minimum deployment target follows the MuApps shared iOS app target on iPhone and iPad,
  and is tvOS 26.1 on Apple TV.
- Bundle identifier: `app.muukii.ambientlight`.
- User-facing display name: Dusklit.
- The app icon is the app's own light: a sunset with the light at the lower
  right, filling the whole icon. The tinted and clear appearances use a gray
  version with a wider range, so the edge of the light stays visible.
