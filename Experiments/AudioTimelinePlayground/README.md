# AudioTimeline Playground

An iPhone/iPad lab for the local `AudioTimeline` package. No Verse, account,
download or external media is required. Uses the monorepo's iOS deployment target.

## Run

From the repository root:

```sh
mise audio-timeline-playground
```

This installs Tuist dependencies, generates and opens `MuApps.xcworkspace`.
Select **AudioTimelinePlayground**, choose an iPhone/iPad destination and Run.
The experiment is also part of the workspace's `mise test` build gate; it is
not in the App Store Connect catalog.

## Try it

The editor uses a dark canvas, lavender clip selection and a thin playhead.
Waveforms sample the actual audio file; tapping a clip opens its placement
inspector. The bottom dock stays above the safe area. **Mix** and **Loop** open
native settings sheets; the header menu holds restore and demo replacement.

1. Play the generated 16-second, 120 BPM melody. Scrub, pause and use the rate menu.
2. Use **Add → Import audio** to copy a supported local file into another track.
3. Connect headphones. Tap the empty lane or recording destination to select
   **Microphone** under **Record into**, close the settings sheet, choose
   0.75× and press **Record over audio**. Permission is requested here.
4. Pause/resume, seek or enable a loop while recording. **Finish take** pauses,
   finalizes the CAF, adds the mapped clip regions, and saves the document.
5. Rewind and play at 1×. Inspect clip placement and the source/timeline mapping
   by tapping a clip. **Mix** provides volume/mute and a list of every clip,
   including short or overlapping clips that are hard to tap on the canvas.
6. Add tracks, move/remove clips and remove tracks while not recording. Editing
   pauses playback. **Save session** records the current placement and mix;
   **Restore saved session** reloads it paused at zero, at 1× with looping off.

Loop boundaries are edited with Repeat range off. Enabling it applies a range
at least 100 ms long inside the document. Alignment in milliseconds applies to
the next take; positive values place it later. It is a manual offset, not an
automatic latency measurement.

## Storage and lifecycle

`Documents/document.json` contains the package document with media filenames
instead of absolute container URLs. On restore the host resolves them against
`Documents/Media`, so snapshots survive an app container path change. Imports
are owned copies; security-scoped access ends after copying. CAFs and source
files remain in Files → On My iPhone/iPad → AudioTimeline Playground.

Startup restores the saved session or creates the demo when no snapshot exists.
A failed restore leaves the current document and snapshot intact; an unreadable
snapshot on first launch is reported instead of being overwritten with an empty
document. Load demo explicitly to start again. Restore and Load demo ask before
replacing unsaved edits. They do not delete any audio files, nor does removing a
clip/track. Unreferenced or interrupted take files can be inspected in Files.

Backgrounding, an audio interruption, or disconnecting the active audio device
finalizes capture, releases engine I/O, saves the document and deactivates the
host audio session. Resuming is explicit; there is no background audio mode.
An engine configuration change also pauses the package. A pending permission
request is cancelled when the app backgrounds. Failures are shown in an alert;
capture errors also appear above the transport controls.

The host owns the full-duplex `AVAudioSession` and microphone permission.
Microphone input is never monitored to the output. Headphones avoid acoustic
bleed from the reference. Hardware recording, acoustic alignment, Bluetooth and
route/interruption recovery still require real-device verification.

## Verification

```sh
mise test-audio-timeline-playground
mise test-audio-timeline
```

The focused playground gate builds the app and runs persistence, container
relocation, import ownership, missing-media and track-editing unit tests on
iOS Simulator. It does not drive the UI or claim microphone verification.
Set `MUAPPS_TEST_DESTINATION` to select another installed Simulator.
