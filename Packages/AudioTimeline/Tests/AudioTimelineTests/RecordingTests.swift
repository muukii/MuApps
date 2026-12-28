import AVFAudio
import Foundation
import Testing
@testable import AudioTimeline

@Suite
struct RecordingTests {

  private let format = AVAudioFormat(standardFormatWithSampleRate: 1_000, channels: 1)!

  @Test
  func pauseSeekAndRateChangesCreateMappedRegionsInOneRetainedFile() throws {
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let capture = try RecordingCapture(url: url, format: format)
    capture.setClock(.init(hostTime: host(100), start: 10, rate: 0.5, loop: nil, end: 30))
    capture.consume(try buffer(frames: 4_000, value: 0.25), at: .init(hostTime: host(100)))
    capture.setClock(nil, at: host(104))
    capture.consume(try buffer(frames: 2_000, value: 0.5), at: .init(hostTime: host(104)))
    capture.setClock(.init(hostTime: host(110), start: 20, rate: 1, loop: nil, end: 30))
    capture.consume(try buffer(frames: 2_000, value: 0.75), at: .init(hostTime: host(110)))
    let clips = try capture.finish()
    #expect(clips.count == 2)
    #expect(clips.map(\.position) == [10, 20])
    #expect(clips.map(\.sourceStart) == [0, 4])
    #expect(clips.map(\.sourceDuration) == [4, 2])
    #expect(clips.map(\.timelineRate) == [0.5, 1])
    #expect(clips.map(\.duration) == [2, 2])
    let file = try AVAudioFile(forReading: url)
    #expect(file.length == 6_000)
    let saved = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 6_000)!
    try file.read(into: saved)
    #expect(saved.floatChannelData![0][0] == 0.25)
    #expect(saved.floatChannelData![0][4_000] == 0.75)
  }

  @Test
  func delayedInputKeepsBothMappingsAcrossPauseAndSeek() throws {
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let capture = try RecordingCapture(url: url, format: format)
    capture.setClock(.init(hostTime: host(100), start: 10, rate: 0.5, loop: nil, end: 30))
    capture.setClock(nil, at: host(101))
    capture.setClock(.init(hostTime: host(102), start: 20, rate: 1, loop: nil, end: 30))
    capture.consume(try buffer(frames: 2_000, value: 0.25), at: .init(hostTime: host(100.5)))
    let clips = try capture.finish()
    #expect(clips.map(\.position) == [10.25, 20])
    #expect(clips.map(\.sourceStart) == [0, 0.5])
    #expect(clips.map(\.sourceDuration) == [0.5, 0.5])
    #expect(clips.map(\.timelineRate) == [0.5, 1])
    #expect(try AVAudioFile(forReading: url).length == 1_000)
  }

  @Test
  func aSingleInputBufferIsSplitAtEveryLoopBoundary() throws {
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let capture = try RecordingCapture(url: url, format: format)
    capture.setClock(.init(hostTime: host(100), start: 11, rate: 1, loop: 10..<12, end: 20))
    capture.consume(try buffer(frames: 5_000, value: 0.25), at: .init(hostTime: host(100)))
    let clips = try capture.finish()
    #expect(clips.map(\.position) == [11, 10, 10])
    #expect(clips.map(\.sourceDuration) == [1, 2, 2])
    #expect(clips.map(\.sourceStart) == [0, 1, 3])
    #expect(try AVAudioFile(forReading: url).length == 5_000)
  }

  @Test
  func trimsBeforeArmingAndAfterTheDocumentEnd() throws {
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let capture = try RecordingCapture(url: url, format: format)
    capture.setClock(
      .init(hostTime: host(100), start: 0, rate: 1, loop: nil, end: 2),
      notBefore: host(101)
    )
    capture.consume(try buffer(frames: 4_000, value: 0.25), at: .init(hostTime: host(100)))
    let clips = try capture.finish()
    #expect(clips.count == 1)
    #expect(clips[0].position == 1)
    #expect(clips[0].sourceDuration == 1)
    #expect(try AVAudioFile(forReading: url).length == 1_000)
  }

  @Test
  func negativeAlignmentPreservesTheOpeningBeforeAShortLoopAfterASeek() throws {
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let capture = try RecordingCapture(url: url, format: format, alignmentOffset: -0.5)
    capture.setClock(.init(hostTime: host(100), start: 0, rate: 1, loop: nil, end: 30))
    capture.consume(try buffer(frames: 750, value: 0.25), at: .init(hostTime: host(100)))

    capture.setClock(nil, at: host(101))
    capture.setClock(.init(hostTime: host(102), start: 10, rate: 0.5, loop: 10..<10.125, end: 30))
    capture.consume(try buffer(frames: 1_000, value: 0.75), at: .init(hostTime: host(102)))

    let clips = try capture.finish()
    // The opening stays contiguous through the first pass and splits at the first wrap.
    #expect(clips.map(\.position) == [0, 9.75, 10])
    #expect(clips.map(\.sourceStart) == [0, 0.25, 1])
    #expect(clips.map(\.sourceDuration) == [0.25, 0.75, 0.25])
    #expect(try AVAudioFile(forReading: url).length == 1_250)
  }

  @Test
  func detectsGapsInsteadOfStretchingThePreviousRegion() throws {
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let capture = try RecordingCapture(url: url, format: format)
    capture.setClock(.init(hostTime: host(100), start: 0, rate: 1, loop: nil, end: 20))
    capture.consume(try buffer(frames: 1_000, value: 0.25), at: .init(hostTime: host(100)))
    capture.consume(try buffer(frames: 1_000, value: 0.25), at: .init(hostTime: host(103)))
    let clips = try capture.finish()
    #expect(clips.map(\.position) == [0, 3])
    #expect(clips.map(\.sourceDuration) == [1, 1])
    #expect(clips.map(\.sourceStart) == [0, 1])
  }

  @Test
  func rejectsOverflowingAlignmentWithoutTrappingInTheInputCallback() throws {
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let capture = try RecordingCapture(url: url, format: format, alignmentOffset: .greatestFiniteMagnitude)
    capture.setClock(.init(hostTime: host(100), start: 0, rate: 4, loop: nil, end: 20))
    capture.consume(try buffer(frames: 1_000, value: 0.25), at: .init(hostTime: host(100)))
    #expect(capture.error != nil)
    #expect(throws: AudioTimeline.Failure.self) {
      try capture.finish()
    }
  }

  @Test
  func rejectsUnclockedInputAndPreservesItsFile() throws {
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let capture = try RecordingCapture(url: url, format: format)
    capture.setClock(.init(hostTime: host(100), start: 0, rate: 1, loop: nil, end: 20))
    capture.consume(try buffer(frames: 1_000, value: 0.25), at: .init(sampleTime: 0, atRate: 1_000))
    #expect(capture.error != nil)
    #expect(throws: AudioTimeline.Failure.self) {
      try capture.finish()
    }
    #expect(FileManager.default.fileExists(atPath: url.path))
  }

  private func host(_ seconds: Double) -> UInt64 {
    AVAudioTime.hostTime(forSeconds: seconds)
  }

  private func buffer(frames: AVAudioFrameCount, value: Float) throws -> AVAudioPCMBuffer {
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
    buffer.frameLength = frames
    buffer.floatChannelData![0].update(repeating: value, count: Int(frames))
    return buffer
  }

}
