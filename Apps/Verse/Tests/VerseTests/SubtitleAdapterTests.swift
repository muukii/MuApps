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
      let writableType = SubtitleDocument.writableContentTypes.first {
        $0.preferredFilenameExtension == format.fileExtension
      }
      let filenames = [
        "local-UUID.\(format.fileExtension)",
        "\(format.fileExtension.uppercased())-export.\(format.fileExtension)",
      ]

      #expect(writableType != nil)
      for filename in filenames {
        let filenameExtension = URL(fileURLWithPath: filename).pathExtension
        #expect(filenameExtension == format.fileExtension)
        #expect(filenameExtension == writableType?.preferredFilenameExtension)
      }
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
