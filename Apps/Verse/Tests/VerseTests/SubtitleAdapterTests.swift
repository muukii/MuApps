import Foundation
import Testing
import VerseLibrary

@testable import Verse

@Suite("SRT subtitle decoding")
@MainActor
struct SubtitleAdapterTests {
  @Test
  func decodesMultipleLFCues() throws {
    let content = [
      "1",
      "00:00:01,250 --> 00:00:02,500",
      "First cue",
      "",
      "2",
      "00:00:03,000 --> 00:00:04,750",
      "Second cue",
    ].joined(separator: "\n")

    let subtitle = try decode(content)

    #expect(subtitle.cues.map(\.id) == [1, 2])
    #expect(subtitle.cues.map(\.startTime) == [1.25, 3])
    #expect(subtitle.cues.map(\.endTime) == [2.5, 4.75])
    #expect(subtitle.cues.map(\.text) == ["First cue", "Second cue"])
  }

  @Test
  func decodesMultipleCRLFCuesWithMultilineTextAndTimestamps() throws {
    let content = [
      "1",
      "00:00:01,250 --> 00:00:02,500",
      "First line",
      "Second line",
      "",
      "2",
      "00:00:03,000 --> 00:00:04,750",
      "Second cue",
    ].joined(separator: "\r\n")

    let subtitle = try decode(content)

    #expect(subtitle.cues.map(\.id) == [1, 2])
    #expect(subtitle.cues.map(\.startTime) == [1.25, 3])
    #expect(subtitle.cues.map(\.endTime) == [2.5, 4.75])
    #expect(subtitle.cues.map(\.text) == ["First line\nSecond line", "Second cue"])
  }

  @Test
  func rejectsSRTWithoutValidCues() {
    #expect(throws: SubtitleError.self) {
      try decode("not an SRT")
    }
  }

  private func decode(_ content: String) throws -> Subtitle {
    try SubtitleAdapter.decode(data: Data(content.utf8), format: .srt)
  }
}
