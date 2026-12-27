# AudioTimeline technical contract

`Packages/AudioTimeline` is a standalone Swift 6.2 package for iOS 17+ and macOS 14+. It implements the local-audio scope recovered from Tone, without depending on Verse, SwiftData, StateGraph, or SwiftUI. `Experiments/AudioTimelinePlayground` consumes it as a local Tuist dependency to exercise playback, recording and document persistence; it adds no Verse feature. Run `mise audio-timeline-playground` to generate and open the workspace.

## Ownership

- `AudioTimeline` serializes public transport and document commands on MainActor. Swift Observation covers stored transport/document state; clients sample `position` on their display refresh cycle.
- `AudioTimeline.Document` contains identifiable tracks and clips and can be encoded/decoded by the host. Loading validates all mutable/decoded fields and opens every referenced audio file before replacing the current graph. Loading fails without replacing a working document if media is missing or malformed.
- Track clips may overlap, including multiple recorded takes. All unmuted clips play. Edit a copy of the document and call `load` to add/remove/reposition tracks or clips. `setVolume` updates a track's volume/mute without restarting transport.
- The host owns microphone permission, AVAudioSession, audio-route policy, durable storage, sandbox access/bookmarks, and relative-path resolution after relocation. URLs in a decoded document must be accessible to the process. The package never deletes files or changes an audio session.
- An active recording is owned by the timeline. Explicitly call `stopRecording` to obtain its clip metadata before releasing the timeline. Deinitialization closes the writer and stops the engine, but cannot deliver discarded metadata to the caller.

## Time mapping

For a clip with position `p`, source start `s`, and timeline rate `a`:

```
timeline duration = source duration * a
source position = s + (timeline position - p) / a
audio node playback rate = transport rate / a
```

Imported reference audio normally has `a = 1`. Microphone regions captured at transport rate 0.75 have `a = 0.75`. A rate change starts another region rather than rewriting an earlier region's mapping. Supported transport and clip rates are 0.25...4, keeping derived node rates within AVAudioUnitTimePitch's range.

Each clip has a player → time-pitch → main-mixer chain. Files stream through `scheduleSegment`, rather than loading whole recordings into memory. Region frame counts must fit AVAudioFrameCount and the file; use multiple clips for a source region larger than UInt32.max frames. Scheduling is rounded to source sample boundaries.

Playback starts at a shared future host time. Per-node downstream presentation-latency estimates align their estimated output presentation times. The transport clock starts at that presentation time. `AVAudioTime` input timestamps place captured samples on this clock; callback arrival time is not the position source. This is engine-clock alignment, not a guarantee of acoustic alignment for every route. `alignmentOffset` is a host-calibrated correction in wall seconds; positive values place captured audio later by `offset * transportRate` timeline seconds. Default is zero. Device input timestamp accuracy and Bluetooth/device latency estimates require device measurement.

## Transport and recording lifecycle

- `play` is idempotent; playing from the document end restarts at zero. `pause` freezes position and stops all scheduled player work. Repeated pauses do not advance time.
- `suspend` pauses, finalizes active capture and stops engine I/O, retaining position/rate/loop/document. The host calls it before deactivating its audio session. Unlike pause, it disarms recording; the next play restarts I/O. Paused position changes participate in Swift Observation; running position still needs display-cycle sampling.
- `seek`, rate changes, and changing the loop suspend the current capture region, reschedule players, then resume capture at the new clock. The scheduling lead-in is excluded from recording. Seeking to the document end pauses there.
- `startRecording` requires active playback, an existing destination track, and a new CAF path in an existing directory. It rejects overwrite attempts. The input format must be available before installing the tap; microphone input is never connected to the playback mixer.
- Capture writes to one PCM CAF under a writer lock shared with transport commands. Paused samples are discarded. Closed transport windows are retained until delayed tap buffers arrive, so a buffer spanning a pause/seek/rate change uses each window's original mapping. Input discontinuities make new placement regions rather than stretching old metadata. The callback writes the input file synchronously; this is not a hard realtime, zero-allocation recorder. Buffer duration and disk behavior must be profiled on supported devices before shipping.
- Loops are half-open ranges within the document, at least 100 ms long. Playback queues three full future cycles on each clip's serial scheduling queue and replenishes them from rendering callbacks. Cycle positions use absolute source-frame calculations to avoid cumulative rounding error; loop control does not depend on a UI Timer. Scheduling-queue starvation can still underrun, and time-pitch processing can affect boundary transients.
- A single input buffer spanning a loop boundary becomes multiple clip regions pointing into the same CAF. Earlier takes are not played while their file is still open. `stopRecording` closes the writer, adds all captured regions to the target track, rebuilds the playback graph, and resumes if previously playing.
- An engine configuration change pauses transport, finalizes any recording, and rebuilds the graph without automatically resuming on an unfamiliar route. Errors from this recovery are exposed as `lastError`. The host must pause/stop in response to AVAudioSession interruptions and manage session reactivation.
- Input timestamp/write errors stop capture writes and appear as `recordingError`; finalization throws. Files are retained on failure. The caller retains the destination URL for recovery. Finalized metadata must be saved by the app before exit; the package has no autosave.

## Verification

`mise test-audio-timeline` runs macOS Swift Testing scenarios, a Release build, and an iOS Simulator cross-build. Its targeted suite covers document round trips and invalid input; missing-file load atomicity; capture pause/seek/rate mapping; loop boundaries inside one input buffer; timestamp gaps; capture start/end trimming; retained files after failure; and native AVAudioEngine offline rendering of overlaps, track volume, seeks, looping, and differently captured rates.

The offline renderer exercises native player and time-pitch nodes, without microphone permission or an audio output device. Faster-than-realtime rendering refills the same loop queue from the manual render sample clock; hardware playback refills it through native rendering callbacks. Tests do not validate hardware recording, acoustic latency, Bluetooth profiles, route recovery, or AVAudioSession interruptions. A host app and device checks are required before release. Video, AVPlayer/YouTube clock following, waveform/UI, export, and cloud synchronization are outside this package's initial scope.
