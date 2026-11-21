import AVFoundation
import CoreTransferable
import Foundation
import SwiftData
import Testing
import TypedIdentifier
import VerseLibrary

@testable import Verse

/// Characterizes the Home drop import boundary: staging through
/// CoreTransferable and importing an app-owned staged file.
@Suite("Dropped media import")
@MainActor
struct DroppedMediaImportTests {

  @Test("Stages a dropped file under its original name and leaves the original")
  func stagesDroppedFileThroughCoreTransferable() async throws {
    let fixture = try MediaFixture(audioFileNamed: "Lecture 01.caf")
    defer { fixture.cleanUp() }
    let provider = try #require(NSItemProvider(contentsOf: fixture.fileURL))
    // Drag sources such as Files and Finder name their items; CoreTransferable
    // names the received copy after it.
    provider.suggestedName = "Lecture 01.caf"

    let droppedFile = await DroppedMediaFile.load(from: provider)
    let stagedFileURL = try droppedFile.stagedFile.get()

    #expect(droppedFile.fileName == "Lecture 01.caf")
    #expect(stagedFileURL.lastPathComponent == "Lecture 01.caf")
    #expect(stagedFileURL.standardizedFileURL != fixture.fileURL.standardizedFileURL)
    #expect(FileManager.default.contentsEqual(atPath: stagedFileURL.path, andPath: fixture.fileURL.path))
    #expect(FileManager.default.fileExists(atPath: fixture.fileURL.path))

    droppedFile.discardStagedFile()

    #expect(!FileManager.default.fileExists(atPath: stagedFileURL.deletingLastPathComponent().path))
  }

  @Test("Copies a staged file into the library and titles it by file name")
  func importsStagedFile() async throws {
    let service = try makeService()
    defer { service.removeFiles() }
    let fixture = try MediaFixture(audioFileNamed: "Interview.caf")
    defer { fixture.cleanUp() }

    let itemID = try await service.importMedia(fromStagedFile: fixture.fileURL)
    let item = try #require(try service.modelContext.fetch(FetchDescriptor<VideoItem>()).first)
    let storedFileURL = try #require(item.downloadedFileURL)

    #expect(item.typedID == itemID)
    #expect(item.title == "Interview")
    #expect(item.source == .importedFile)
    #expect(item.importedMediaKind == .audio)
    #expect(storedFileURL.pathExtension == "caf")
    #expect(FileManager.default.fileExists(atPath: storedFileURL.path))
    // The caller owns the staged copy and discards it after the import.
    #expect(FileManager.default.fileExists(atPath: fixture.fileURL.path))
  }

  @Test("Leaves an unplayable staged file in place and inserts nothing")
  func rejectsUnplayableStagedFile() async throws {
    let service = try makeService()
    defer { service.removeFiles() }
    let fixture = try MediaFixture(fileNamed: "Broken.mp3", contents: Data("not audio".utf8))
    defer { fixture.cleanUp() }

    await #expect(throws: (any Error).self) {
      try await service.importMedia(fromStagedFile: fixture.fileURL)
    }

    #expect(FileManager.default.fileExists(atPath: fixture.fileURL.path))
    #expect(try service.modelContext.fetch(FetchDescriptor<VideoItem>()).isEmpty)
  }

  private func makeService() throws -> ServiceUnderTest {
    try ServiceUnderTest()
  }
}

/// Keeps an in-memory library alive for as long as its service is used.
@MainActor
private struct ServiceUnderTest {
  let rootURL: URL
  let library: VerseLibraryRuntime
  let service: VideoItemService

  var modelContext: ModelContext { library.modelContainer.mainContext }

  init() throws {
    rootURL = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    library = try VerseLibraryRuntime(rootURL: rootURL, inMemory: true, syncEnabled: false)
    service = VideoItemService(
      content: library.content,
      downloadManager: DownloadManager(modelContainer: library.modelContainer)
    )
  }

  /// Removes the library's media files, which live on disk even for an
  /// in-memory store.
  func removeFiles() {
    try? FileManager.default.removeItem(at: rootURL)
  }

  func importMedia(fromStagedFile stagedFileURL: URL) async throws -> VideoItem.TypedID {
    try await service.importMedia(fromStagedFile: stagedFileURL)
  }
}

/// A file in its own temporary directory, standing in for one the user drops.
private struct MediaFixture {
  let fileURL: URL

  /// Writes a short silent PCM file that AVFoundation reports as playable audio.
  init(audioFileNamed fileName: String) throws {
    fileURL = try Self.makeDirectory().appending(path: fileName)
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_410))
    buffer.frameLength = buffer.frameCapacity
    let file = try AVAudioFile(forWriting: fileURL, settings: format.settings)
    try file.write(from: buffer)
    file.close()
  }

  init(fileNamed fileName: String, contents: Data) throws {
    fileURL = try Self.makeDirectory().appending(path: fileName)
    try contents.write(to: fileURL)
  }

  func cleanUp() {
    try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent())
  }

  private static func makeDirectory() throws -> URL {
    let directoryURL = FileManager.default.temporaryDirectory
      .appending(path: "VerseTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    return directoryURL
  }
}
