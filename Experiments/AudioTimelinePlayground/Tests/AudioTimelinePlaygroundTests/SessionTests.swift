import AudioTimeline
import AVFAudio
import Foundation
import Testing
@testable import AudioTimelinePlayground

@MainActor
@Suite
struct SessionTests {

  @Test
  func savedSessionSurvivesContainerRelocation() throws {
    let directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let relocated = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {
      try? FileManager.default.removeItem(at: directory)
      try? FileManager.default.removeItem(at: relocated)
    }
    let session = try PlaygroundSession(directory: directory)
    try session.open()
    #expect(session.timeline.document.duration == 16)
    #expect(session.timeline.document.tracks.count == 2)
    let media = try #require(session.timeline.document.tracks.first?.clips.first?.url)
    let file = try AVAudioFile(forReading: media)
    #expect(file.length == 768_000)
    let samples = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 24_000)!
    try file.read(into: samples)
    #expect((0..<Int(samples.frameLength)).contains { abs(samples.floatChannelData![0][$0]) > 0.1 })

    var document = session.timeline.document
    document.tracks[1].clips = [
      .init(url: media, sourceStart: 1, sourceDuration: 4, position: 3, timelineRate: 0.75),
    ]
    try session.timeline.load(document)
    try session.timeline.setVolume(0.3, isMuted: true, trackID: document.tracks[1].id)
    try session.moveClip(document.tracks[0].clips[0].id, to: 2.25)
    try session.timeline.setRate(0.75)
    try session.timeline.setLoop(4..<8)
    try session.save()
    let snapshot = session.timeline.document
    let data = try Data(contentsOf: directory.appendingPathComponent("document.json"))
    #expect(!String(decoding: data, as: UTF8.self).contains(directory.path))

    try FileManager.default.copyItem(at: directory, to: relocated)
    let reopened = try PlaygroundSession(directory: relocated)
    try reopened.open()
    let restored = reopened.timeline.document
    #expect(restored.tracks.map(\.id) == snapshot.tracks.map(\.id))
    #expect(restored.tracks[0].clips[0].position == 2.25)
    #expect(restored.tracks[1].volume == 0.3)
    #expect(restored.tracks[1].isMuted)
    #expect(restored.tracks[1].clips[0].sourceStart == 1)
    #expect(restored.tracks[1].clips[0].timelineRate == 0.75)
    #expect(restored.tracks[1].clips[0].duration == 3)
    #expect(restored.tracks[0].clips[0].url.deletingLastPathComponent() == relocated.appendingPathComponent("Media", isDirectory: true))
    #expect(reopened.timeline.position == 0)
    #expect(reopened.timeline.rate == 1)
    #expect(reopened.timeline.loopRange == nil)
    #expect(!reopened.timeline.isPlaying)
  }

  @Test
  func missingMediaAndInvalidImportsPreserveCurrentDocument() throws {
    let directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let session = try PlaygroundSession(directory: directory)
    try session.open()
    let original = session.timeline.document
    let media = try #require(original.tracks.first?.clips.first?.url)
    let invalid = directory.appendingPathComponent("broken.wav")
    try Data("not audio".utf8).write(to: invalid)
    let beforeImport = try FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("Media").path)
    #expect(throws: (any Error).self) { try session.importAudio(from: invalid) }
    #expect(session.timeline.document == original)
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("Media").path) == beforeImport)

    try FileManager.default.removeItem(at: media)
    #expect(throws: (any Error).self) { try session.restore() }
    #expect(session.timeline.document == original)
  }

  @Test
  func corruptSnapshotIsNotOverwrittenByAnEmptySession() throws {
    let directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let session = try PlaygroundSession(directory: directory)
    let url = directory.appendingPathComponent("document.json")
    let damaged = Data("{ broken document".utf8)
    try damaged.write(to: url)
    #expect(throws: (any Error).self) { try session.open() }
    #expect(!session.hasLoadedSession)
    #expect(throws: (any Error).self) { try session.save() }
    #expect(try Data(contentsOf: url) == damaged)
  }

  @Test
  func importedAudioAndTrackEditsRemainOwnedByTheSession() throws {
    let directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let external = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {
      try? FileManager.default.removeItem(at: directory)
      try? FileManager.default.removeItem(at: external)
    }
    let fixture = try PlaygroundSession(directory: external)
    try fixture.open()
    let source = try #require(fixture.timeline.document.tracks.first?.clips.first?.url)
    let session = try PlaygroundSession(directory: directory)
    try session.open()
    try session.importAudio(from: source)
    let imported = try #require(session.timeline.document.tracks.last?.clips.first)
    #expect(imported.url != source)
    #expect(session.timeline.document.tracks.count == 3)
    try session.save()
    try FileManager.default.removeItem(at: source)
    try session.restore()
    #expect(FileManager.default.fileExists(atPath: imported.url.path))

    try session.timeline.seek(to: 6)
    try session.addTrack()
    let selected = try #require(session.recordingTrackID)
    #expect(session.timeline.document.tracks.last?.id == selected)
    #expect(session.timeline.position == 6)
    try session.removeTrack(selected)
    #expect(session.recordingTrackID == session.timeline.document.tracks.last?.id)
    try session.moveClip(imported.id, to: 3)
    #expect(session.timeline.document.duration == 19)
    try session.removeClip(imported.id)
    #expect(session.timeline.document.duration == 16)
    #expect(FileManager.default.fileExists(atPath: imported.url.path))
  }

}
