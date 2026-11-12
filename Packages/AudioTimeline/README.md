# AudioTimeline

Try the iPhone/iPad app with `mise audio-timeline-playground` from the repository
root. See [the playground guide](../../Experiments/AudioTimelinePlayground/README.md)
for recording, track placement, looping and saving/restoring a session.

Local-file multitrack playback and microphone recording on one timeline. An independent Swift package with no app or UI dependencies.

```swift
import AudioTimeline

let original = AudioTimeline.Track(name: "Original", clips: [
  .init(url: audioURL, sourceDuration: audioDuration),
])
let voice = AudioTimeline.Track(name: "Voice")
let timeline = try AudioTimeline(document: .init(tracks: [original, voice]))

try timeline.setLoop(10..<20)
try timeline.setRate(0.75)
try timeline.play()
try timeline.startRecording(to: newCAFURL, trackID: voice.id)

// Later, after recording:
let clips = try timeline.stopRecording()
try timeline.setRate(1)
try timeline.seek(to: 10)
```

Create and control the timeline on MainActor. The host grants microphone permission, configures full-duplex audio, supplies a **new** `.caf` URL in an existing directory, and uses headphones. On iOS, configure and activate `AVAudioSession` before playback; the package never changes that process-wide session. On macOS, the host needs its microphone usage description and audio-input entitlement when sandboxed.

```swift
// Save the document alongside its audio files; the package never deletes them.
let data = try JSONEncoder().encode(timeline.document)
let document = try JSONDecoder().decode(AudioTimeline.Document.self, from: data)
try timeline.load(document) // Paused at zero; stop recording before loading.
```

A clip's `timelineRate` is timeline seconds per file second: four seconds captured at 0.75× occupy three timeline seconds. Playback uses `transportRate / clip.timelineRate`, so changing playback speed retains the captured time correspondence.

`pause()` suspends capture while leaving recording armed. Resume, seek, rate changes, and loop wraps create separate mapped regions in one recording file. `stopRecording()` finalizes that file and adds its clips to the target track. Captured regions are available for playback after finalization.

Run `mise test-audio-timeline` from the repository root. See [the technical contract](../../docs/AUDIO_TIMELINE.md) for lifecycle, timing, and verification limits.
