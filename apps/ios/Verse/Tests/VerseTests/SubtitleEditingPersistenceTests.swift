import VerseLibrary
import Foundation
import SwiftData
import Testing

@testable import Verse

@Suite("Subtitle edit persistence")
@MainActor
struct SubtitleEditingPersistenceTests {
  @Test
  func localTranscriptionRespectsPendingAssetsAndNewEdits() throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let library = try VerseLibraryRuntime(rootURL: root, inMemory: true, syncEnabled: false)
    let content = library.content
    let item = VideoItem(videoID: "clip", url: "", source: .importedFile)
    item.downloadedFileName = "original.m4a"
    let identity = content.playbackIdentity(for: item)
    func source(_ subtitle: Subtitle?) -> PlayerTranscriptionSource {
      .init(playback: identity, revision: "incoming", subtitles: subtitle)
    }
    let empty = PlayerTranscriptionSource(playback: identity, revision: nil, subtitles: nil)
    #expect(empty.needsAutomaticTranscription)
    #expect(empty.canSave(for: item, in: content, visibleSubtitles: nil))
    #expect(source(nil).isWaitingForDocument)
    #expect(!source(nil).needsAutomaticTranscription)

    let cue = Subtitle.Cue(id: 1, startTime: 0, endTime: 1, text: "Hello")
    let plain = Subtitle([cue])
    #expect(source(plain).needsAutomaticTranscription)
    #expect(!source(Subtitle([cue], manuallyEditedAt: .now)).needsAutomaticTranscription)
    let timed = Subtitle.Cue(
      id: 1, startTime: 0, endTime: 1, text: "Hello",
      wordTimings: [.init(text: "Hello", startTime: 0, endTime: 1)]
    )
    #expect(!source(Subtitle([timed])).needsAutomaticTranscription)
    #expect(!empty.canSave(for: item, in: content, visibleSubtitles: plain))
    item.downloadedFileName = "original.mp4"
    #expect(!empty.canSave(for: item, in: content, visibleSubtitles: nil))
  }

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
