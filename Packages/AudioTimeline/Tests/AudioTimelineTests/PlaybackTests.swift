import AVFAudio
import Foundation
import Testing
@testable import AudioTimeline

@Suite(.serialized) @MainActor
struct PlaybackTests {

  @Test
  func mixesOverlappingClipsAndRespectsTrackVolume() throws {
    let url = try makeFile(duration: 1, value: 0.25)
    defer { try? FileManager.default.removeItem(at: url) }
    let document = AudioTimeline.Document(tracks: [
      .init(name: "Original", clips: [.init(url: url, sourceDuration: 0.3, position: 0.1)]),
      .init(name: "Voice", volume: 0.5, clips: [.init(url: url, sourceDuration: 0.3, position: 0.3)]),
    ])
    let output = try render(document, seconds: 0.8)
    #expect(abs(average(output, at: 0.22) - 0.25) < 0.03)
    #expect(abs(average(output, at: 0.35) - 0.375) < 0.03)
    #expect(abs(average(output, at: 0.50) - 0.125) < 0.03)
    #expect(abs(average(output, at: 0.72)) < 0.001)
  }

  @Test
  func seekingPastOneClipStillSchedulesLaterClips() throws {
    let url = try makeFile(duration: 1, value: 0.25)
    defer { try? FileManager.default.removeItem(at: url) }
    let document = AudioTimeline.Document(tracks: [
      .init(name: "Original", clips: [
        .init(url: url, sourceDuration: 0.1),
        .init(url: url, sourceDuration: 0.3, position: 1),
      ]),
    ])
    let output = try render(document, position: 0.8, seconds: 0.7)
    #expect(abs(average(output, at: 0.08)) < 0.001)
    #expect(abs(average(output, at: 0.35) - 0.25) < 0.03)
    #expect(abs(average(output, at: 0.62)) < 0.001)
  }

  @Test
  func loopClipsOutsideTheRangeRemainSilent() throws {
    let url = try makeFile(duration: 1, value: 0.25)
    defer { try? FileManager.default.removeItem(at: url) }
    let document = AudioTimeline.Document(tracks: [
      .init(name: "Loop", clips: [
        .init(url: url, sourceDuration: 0.1, position: 0.1),
        .init(url: url, sourceDuration: 0.1, position: 0.8),
      ]),
    ])
    let output = try render(document, loop: 0..<0.3, seconds: 0.85)
    for time in [0.15, 0.45, 0.75] {
      #expect(abs(average(output, at: time) - 0.25) < 0.03)
    }
    for time in [0.05, 0.25, 0.35, 0.55, 0.65] {
      #expect(abs(average(output, at: time)) < 0.01)
    }
  }

  @Test
  func slowCapturedAudioOccupiesItsTimelineDurationAtNormalPlaybackRate() throws {
    let url = try makeFile(duration: 1, value: 0.25)
    defer { try? FileManager.default.removeItem(at: url) }
    let document = AudioTimeline.Document(tracks: [
      .init(name: "Voice", clips: [
        .init(url: url, sourceDuration: 0.8, position: 0.1, timelineRate: 0.5),
      ]),
    ])
    let output = try render(document, seconds: 0.9)
    #expect(abs(average(output, at: 0.28) - 0.25) < 0.05)
    #expect(abs(average(output, at: 0.8)) < 0.01)
  }

  private func makeFile(duration: Double, value: Float) throws -> URL {
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    let frames = AVAudioFrameCount(duration * format.sampleRate)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
    buffer.frameLength = frames
    buffer.floatChannelData![0].update(repeating: value, count: Int(frames))
    do {
      let file = try AVAudioFile(forWriting: url, settings: format.settings)
      try file.write(from: buffer)
    }
    return url
  }

  private func render(
    _ document: AudioTimeline.Document,
    position: Double = 0,
    rate: Double = 1,
    loop: Range<Double>? = nil,
    seconds: Double
  ) throws -> [Float] {
    let graph = try PlaybackGraph(document: document)
    defer { graph.stop() }
    let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!
    try graph.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
    try graph.engine.start()
    graph.schedule(position: position, rate: rate, loop: loop, startTime: .init(sampleTime: 0, atRate: 48_000))
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512)!
    let target = Int(seconds * 48_000)
    var result: [Float] = []
    var retries = 0
    while result.count < target {
      let count = AVAudioFrameCount(min(512, target - result.count))
      switch try graph.engine.renderOffline(count, to: buffer) {
      case .success:
        result.append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        retries = 0
      case .cannotDoInCurrentContext:
        retries += 1
        try #require(retries < 10_000)
      case .error, .insufficientDataFromInputNode:
        Issue.record("Offline rendering failed")
        return result
      @unknown default:
        Issue.record("Unknown rendering status")
        return result
      }
    }
    return result
  }

  private func average(_ samples: [Float], at seconds: Double) -> Float {
    let start = Int((seconds - 0.005) * 48_000)
    return samples[start..<(start + 480)].reduce(0, +) / 480
  }

}
