import VerseLibrary
import Foundation
import Testing

@testable import Verse

@Suite("Video item media presentation")
struct VideoItemTests {
  @Test @MainActor
  func recentlyPlayedExcludesUnplayedItemsAndMovesReplaysToTheFront() throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let library = try VerseLibraryRuntime(rootURL: root, inMemory: true, syncEnabled: false)
    let content = library.content
    let history = try (0..<12).map { index in
      try content.upsertYouTube(
        videoID: .init(rawValue: "recent-\(index)"), url: "https://example.com/\(index)",
        title: nil, author: nil, thumbnailURL: nil
      )
    }
    #expect(RecentlyPlayed.items(in: history).isEmpty)
    for item in history.prefix(11) {
      try content.updatePlaybackPosition(videoID: item.videoID, position: nil)
    }
    let recent = RecentlyPlayed.items(in: history)
    #expect(recent.map(\.id) == history[1...10].reversed().map(\.id))

    try content.updatePlaybackPosition(videoID: history[3].videoID, position: 8)
    let replayed = RecentlyPlayed.items(in: Array(history.reversed()))
    #expect(replayed.first?.id == history[3].id)
    #expect(Set(replayed.map(\.id)).count == 10)
    try content.deleteHistoryItems([history[3]])
    let remaining = RecentlyPlayed.items(in: try content.allVideos())
    #expect(remaining.first?.id == history[10].id)
    #expect(remaining.last?.id == history[0].id)
  }

  @Test
  func audioOnlyPresentationIsDerivedFromImportedMediaKind() {
    let audioItem = VideoItem(
      videoID: "imported-audio",
      url: "audio.m4a",
      source: .importedFile,
      importedMediaKind: .audio
    )
    let videoItem = VideoItem(
      videoID: "imported-video",
      url: "video.mp4",
      source: .importedFile,
      importedMediaKind: .video
    )
    let youtubeItem = VideoItem(
      videoID: "youtube-video",
      url: "https://www.youtube.com/watch?v=youtube-video"
    )

    #expect(audioItem.isAudioOnly)
    #expect(videoItem.isAudioOnly == false)
    #expect(youtubeItem.isAudioOnly == false)
  }
}
