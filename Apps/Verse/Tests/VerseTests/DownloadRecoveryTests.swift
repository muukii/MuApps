import Containerization
import Foundation
import MuAppRuntime
import SwiftData
import Testing
import VerseLibrary

@testable import Verse

/// Restored jobs must terminate cleanly even when their source URLs no longer work.
@Suite("Download recovery", .serialized)
@MainActor
struct DownloadRecoveryTests {

  @Test
  func failedRestoredJobsAdvanceQueueAndNeverPublishFiles() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    let first = VideoItem(videoID: "first-recovery", url: "https://example.com/first")
    let second = VideoItem(videoID: "second-recovery", url: "https://example.com/second")
    for item in [first, second] {
      let state = DownloadStateEntity(streamURL: "unsupported://video", fileExtension: "mp4")
      state.status = .downloading
      item.downloadState = state
      context.insert(item)
    }
    second.downloadState?.audioStreamURL = "unsupported://audio"
    try context.save()
    let manager = DownloadManager(modelContainer: container)

    await manager.restorePendingDownloads()
    let deadline = Date().addingTimeInterval(5)
    while !manager.pendingItemIDs.isEmpty && Date() < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(manager.pendingItemIDs.isEmpty)
    for item in [first, second] {
      let progress = try #require(manager.downloadProgress(for: item.videoID))
      guard case .failed = progress.state else {
        Issue.record("Failed download remained in a nonterminal state")
        continue
      }
      #expect(progress.errorMessage != nil)
    }
    let persistedItems = try ModelContext(container).fetch(FetchDescriptor<VideoItem>())
    #expect(persistedItems.allSatisfy { $0.downloadedFileName == nil && $0.downloadState == nil })
  }

  @Test
  func cancellingRestoredJobsClearsQueueAndPersistence() async throws {
    let container = try makeContainer()
    let context = container.mainContext
    let item = VideoItem(videoID: "cancel-recovery", url: "https://example.com/cancel")
    item.downloadState = DownloadStateEntity(
      streamURL: "unsupported://video", fileExtension: "mp4", audioStreamURL: "unsupported://audio"
    )
    context.insert(item)
    try context.save()
    let manager = DownloadManager(modelContainer: container)
    await manager.restorePendingDownloads()
    manager.cancelDownload(itemID: item.typedID)

    let deadline = Date().addingTimeInterval(5)
    while !manager.pendingItemIDs.isEmpty && Date() < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(manager.pendingItemIDs.isEmpty)
    #expect(manager.downloadProgress(for: item.videoID) == nil)
    let saved = try #require(try ModelContext(container).fetch(FetchDescriptor<VideoItem>()).first)
    #expect(saved.downloadedFileName == nil)
    #expect(saved.downloadState == nil)
  }

  @Test
  func independentLibrariesAndDownloads() async throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let runtime = ContainerRuntime<VerseAppServices>(
      rootDirectory: .init(url: root),
      namespace: "VerseTests",
      makeInstance: VerseAppServices.init(context:)
    )
    let first = try await runtime.create(.init())
    let second = try await runtime.create(.init())
    let a = try #require(first.instance)
    let b = try #require(second.instance)
    defer {
      UserDefaults.standard.removePersistentDomain(forName: a.context.resourceName)
      UserDefaults.standard.removePersistentDomain(forName: b.context.resourceName)
    }
    a.context.defaults.set("japanese", forKey: ExplanationLanguage.storageKey)
    #expect(b.context.defaults.string(forKey: ExplanationLanguage.storageKey) == nil)
    #expect(a.downloads.directory != b.downloads.directory)
    #expect(a.downloads.directory.path.hasPrefix(a.context.directory.path + "/"))
    let source = root.appending(path: "track.mp3")
    try Data([1, 2, 3]).write(to: source)
    let item = try await a.library.content.importMedia(
      from: source, title: "Track", kind: .audio, duration: nil
    )
    let media = try #require(item.downloadedFileURL)
    #expect(media.standardizedFileURL.path.hasPrefix(a.context.directory.standardizedFileURL.path + "/"))
    #expect(try b.library.content.allVideos().isEmpty)

    let queued = try a.library.content.upsertYouTube(
      videoID: "only-in-a", url: "https://example.com", title: nil, author: nil, thumbnailURL: nil
    )
    queued.downloadState = DownloadStateEntity(streamURL: "unsupported://video", fileExtension: "mp4")
    try #require(queued.modelContext).save()
    await a.downloads.restorePendingDownloads()
    #expect(a.downloads.downloadProgress(for: queued.videoID) != nil)
    #expect(b.downloads.downloadProgress(for: queued.videoID) == nil)

    try await runtime.retire(first.id)
    #expect(a.transcription !== b.transcription)
    await #expect(throws: CancellationError.self) {
      try await a.transcription.transcribe(fileURL: media) { _ in }
    }
    #expect(a.downloads.pendingItemIDs.isEmpty)
    #expect(a.downloads.activeDownloads.isEmpty)
    #expect(b.context.phase == .active)
    let remaining = try b.library.content.upsertYouTube(
      videoID: "still-active", url: "https://example.com", title: nil, author: nil, thumbnailURL: nil
    )
    #expect(try b.library.content.allVideos().count == 1)
    remaining.downloadState = DownloadStateEntity(streamURL: "unsupported://video", fileExtension: "mp4")
    try #require(remaining.modelContext).save()
    await b.downloads.restorePendingDownloads()
    #expect(b.downloads.downloadProgress(for: remaining.videoID) != nil)
    try await runtime.retire(second.id)
  }

  @Test
  func downloadedFileSurvivesLibraryReopening() throws {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appending(path: "Downloads/movie.mp4")
    do {
      let library = try VerseLibraryRuntime(rootURL: root, syncEnabled: false)
      let item = try library.content.upsertYouTube(
        videoID: "saved", url: "https://example.com", title: nil, author: nil, thumbnailURL: nil
      )
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true
      )
      try Data([1, 2, 3]).write(to: file)
      item.downloadedFileURL = file
      try #require(item.modelContext).save()
    }
    let reopened = try VerseLibraryRuntime(rootURL: root, syncEnabled: false)
    let item = try #require(try reopened.content.findItem(videoID: "saved"))
    let resolved = try #require(item.downloadedFileURL)
    #expect(resolved.standardizedFileURL.path == file.standardizedFileURL.path)
    #expect(try Data(contentsOf: resolved) == Data([1, 2, 3]))
  }

  private func makeContainer() throws -> ModelContainer {
    try ModelContainer(
      for: VideoItem.self, DownloadStateEntity.self, TranscriptionSession.self,
      TranscriptionEntry.self, Playlist.self, PlaylistEntry.self, SubtitleBookmark.self,
      TranscriptDocument.self, PlaybackProgress.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    )
  }

}
