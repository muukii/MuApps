import Foundation
import SwiftUI
import Testing
import UniformTypeIdentifiers
import VerseLibrary

@testable import Verse

@Suite("Subtitle format support")
@MainActor
struct SubtitleAdapterTests {
  @Test
  func advertisedFormatsAreSupportedByTheAdapter() throws {
    let expectedFormats: [SubtitleFormat] = [.srt, .vtt]
    #expect(SubtitleFormat.allCases == expectedFormats)
    #expect(SubtitleFormat.allCases.map { $0.fileExtension } == ["srt", "vtt"])

    let subtitles = Subtitle([
      Subtitle.Cue(id: 1, startTime: 0, endTime: 1.5, text: "Hello"),
    ])

    for format in SubtitleFormat.allCases {
      let encoded = SubtitleAdapter.encode(subtitles, format: format)
      let decoded = try SubtitleAdapter.decode(data: Data(encoded.utf8), format: format)
      #expect(decoded == subtitles)
    }
  }

  @Test
  func emptySubtitlesCanBeExportedInSupportedFormats() {
    #expect(SubtitleAdapter.encode(Subtitle(), format: .srt).isEmpty)
    #expect(SubtitleAdapter.encode(Subtitle(), format: .vtt) == "WEBVTT\n\n")
  }

  @Test
  func subtitleDocumentTypesMatchSupportedExportExtensions() {
    let expectedExtensions = SubtitleFormat.allCases.map(\.fileExtension)
    let readableExtensions = SubtitleDocument.readableContentTypes.compactMap(\.preferredFilenameExtension)
    let writableExtensions = SubtitleDocument.writableContentTypes.compactMap(\.preferredFilenameExtension)

    #expect(readableExtensions == expectedExtensions)
    #expect(writableExtensions == expectedExtensions)

    for format in SubtitleFormat.allCases {
      let readableType = SubtitleDocument.readableContentTypes.first {
        $0.preferredFilenameExtension == format.fileExtension
      }
      let writableType = SubtitleDocument.writableContentTypes.first {
        $0.preferredFilenameExtension == format.fileExtension
      }
      let filenameType = UTType(filenameExtension: format.fileExtension)

      #expect(readableType == filenameType)
      #expect(writableType == filenameType)
      #expect(writableType?.preferredFilenameExtension == format.fileExtension)
    }
  }

  @Test
  func unsupportedImportExtensionsFailClearly() throws {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("\(UUID().uuidString).sbv")
    try Data("subtitle".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    do {
      _ = try SubtitleAdapter.decode(from: url)
      Issue.record("Expected an unsupported-format error")
    } catch {
      #expect(error is SubtitleError)
      #expect(error.localizedDescription == "Unsupported subtitle format")
    }
  }
}

@Suite("SRT subtitle decoding")
@MainActor
struct SRTSubtitleDecodingTests {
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
