import VerseLibrary
import Foundation
import SwiftData
import Testing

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

  private func makeContainer() throws -> ModelContainer {
    try ModelContainer(
      for: VideoItem.self, DownloadStateEntity.self, TranscriptionSession.self,
      TranscriptionEntry.self, Playlist.self, PlaylistEntry.self, SubtitleBookmark.self,
      TranscriptDocument.self, PlaybackProgress.self,
      configurations: ModelConfiguration(isStoredInMemoryOnly: true)
    )
  }

}
