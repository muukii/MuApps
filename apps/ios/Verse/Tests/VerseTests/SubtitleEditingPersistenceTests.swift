import VerseLibrary
import Foundation
import SwiftData
import Testing

@testable import Verse

@Suite("Subtitle edit persistence")
@MainActor
struct SubtitleEditingPersistenceTests {
  @Test
  func editedTranscriptPersistsAndMergedBookmarksAreDeduplicated() throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let library = try VerseLibraryRuntime(rootURL: root, inMemory: true, syncEnabled: false)
    let container = library.modelContainer
    let service = library.content

    let firstCue = Subtitle.Cue(
      id: 1,
      startTime: 0,
      endTime: 2,
      text: "First"
    )
    let secondCue = Subtitle.Cue(
      id: 2,
      startTime: 2,
      endTime: 4,
      text: "Second"
    )
    let item = try service.upsertYouTube(
      videoID: "subtitle-edit-test", url: "https://example.com/video",
      title: nil, author: nil, thumbnailURL: nil
    )
    try service.updateCachedSubtitles(videoID: item.videoID, subtitles: Subtitle([firstCue, secondCue]))
    try service.toggleSubtitleBookmark(video: item, cue: firstCue)
    try service.toggleSubtitleBookmark(video: item, cue: secondCue)

    let edited = try SubtitleEditor.merge(
      try #require(item.cachedSubtitles),
      cueID: firstCue.id,
      direction: .next,
      editedAt: Date(timeIntervalSince1970: 1_800_000_000)
    )

    try service.updateEditedSubtitles(video: item, subtitles: edited)

    let verificationContext = ModelContext(container)
    let videoIDRaw = item.videoID.rawValue
    let descriptor = FetchDescriptor<VideoItem>(
      predicate: #Predicate { $0._videoID == videoIDRaw }
    )
    let persistedItem = try #require(verificationContext.fetch(descriptor).first)
    let persistedBookmark = try #require(persistedItem.subtitleBookmarks.first)

    #expect(persistedItem.cachedSubtitles == edited)
    #expect(persistedItem.subtitleBookmarks.count == 1)
    #expect(persistedBookmark.startTime == 0)
    #expect(persistedBookmark.endTime == 4)
    #expect(persistedBookmark.text == "First Second")
  }
}
