import AVFAudio
import Foundation
import Observation
import os
import Testing
@testable import AudioTimeline

@Suite
struct TimelineTests {

  @Test
  func capturedRateSurvivesDocumentRoundTrip() throws {
    let clip = AudioTimeline.Clip(
      url: URL(fileURLWithPath: "/recordings/take.caf"),
      sourceStart: 2,
      sourceDuration: 4,
      position: 10,
      timelineRate: 0.75
    )
    let document = AudioTimeline.Document(tracks: [.init(name: "Voice", clips: [clip])])
    let restored = try JSONDecoder().decode(
      AudioTimeline.Document.self,
      from: JSONEncoder().encode(document)
    )
    #expect(restored == document)
    #expect(restored.duration == 13)
    #expect(clip.sourceTime(at: 11.5) == 4)
    // A 1.5-second move in the timeline advances two seconds in the captured file.
    #expect(clip.sourceTime(at: 11.5) - clip.sourceTime(at: 10) == 2)
  }

  @Test
  func rejectsInvalidDecodedOrEditedDocuments() throws {
    var track = AudioTimeline.Track(name: "Voice")
    track.clips = [.init(url: URL(fileURLWithPath: "/a.caf"), sourceDuration: 1, timelineRate: 0)]
    #expect(throws: AudioTimeline.Failure.self) {
      try AudioTimeline.Document(tracks: [track]).validate()
    }
    track.clips = []
    #expect(throws: AudioTimeline.Failure.self) {
      try AudioTimeline.Document(tracks: [track, track]).validate()
    }
    track.volume = .nan
    #expect(throws: AudioTimeline.Failure.self) {
      try AudioTimeline.Document(tracks: [track]).validate()
    }
  }

  @Test
  func sharedClockWrapsAndClampsWithoutUnsignedUnderflow() {
    let clock = TimelineClock(hostTime: host(100), start: 11, rate: 0.5, loop: 10..<12, end: 20)
    #expect(clock.position(at: host(99)) == 11)
    #expect(abs(clock.position(at: host(101)) - 11.5) < 0.000001)
    #expect(abs(clock.position(at: host(102)) - 10) < 0.000001)
    #expect(abs(clock.position(at: host(110)) - 10) < 0.000001)
    let finite = TimelineClock(hostTime: host(100), start: 5, rate: 2, loop: nil, end: 8)
    #expect(finite.position(at: host(110)) == 8)
  }

  @Test @MainActor
  func loadingMissingMediaPreservesTheExistingDocument() throws {
    let original = AudioTimeline.Document(tracks: [.init(name: "Voice")])
    let timeline = try AudioTimeline(document: original)
    let invalid = AudioTimeline.Document(tracks: [.init(name: "Missing", clips: [
      .init(url: URL(fileURLWithPath: "/missing/audio.caf"), sourceDuration: 1),
    ])])
    #expect(throws: (any Error).self) {
      try timeline.load(invalid)
    }
    #expect(timeline.document == original)
    #expect(timeline.position == 0)
    #expect(!timeline.isPlaying)
    #expect(throws: AudioTimeline.Failure.self) {
      try timeline.setRate(0)
    }
  }

  private func host(_ seconds: Double) -> UInt64 {
    AVAudioTime.hostTime(forSeconds: seconds)
  }

  @Test @MainActor
  func pausedSeeksNotifyObserversAndSuspendPreservesTransport() throws {
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    defer { try? FileManager.default.removeItem(at: url) }
    do {
      let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000)!
      buffer.frameLength = buffer.frameCapacity
      try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    }
    let document = AudioTimeline.Document(tracks: [.init(name: "Source", clips: [
      .init(url: url, sourceDuration: 1),
    ])])
    let timeline = try AudioTimeline(document: document)
    let notified = OSAllocatedUnfairLock(initialState: false)
    withObservationTracking {
      _ = timeline.position
    } onChange: {
      notified.withLock { $0 = true }
    }
    try timeline.seek(to: 0.5)
    #expect(notified.withLock { $0 })
    try timeline.setRate(0.75)
    try timeline.setLoop(0.9..<1)
    #expect(timeline.loopRange == 0.9..<1)
    #expect(throws: AudioTimeline.Failure.self) {
      try timeline.setLoop(0.901..<1)
    }
    try timeline.setLoop(0.1..<0.9)
    try timeline.suspend()
    #expect(timeline.position == 0.5)
    #expect(timeline.rate == 0.75)
    #expect(timeline.loopRange == 0.1..<0.9)
    #expect(timeline.document == document)
    #expect(!timeline.isPlaying)
    #expect(!timeline.isRecording)
  }

}
