import CloudKitData
import CloudKitDataStack
import Foundation
import Observation
import SwiftData
import Synchronization
import Testing

@testable import VerseLibrary

@Suite("Verse private library")
@MainActor
struct VerseLibraryTests {

  @Test
  func batchFailureDetailsGroupMatchingErrorsWithoutRecordIdentifiers() {
    func change(_ name: String, _ type: String, error: String?) -> CloudDataPendingMutationSnapshot {
      .init(
        recordName: name, recordType: type, kind: .save, enqueuedAt: .now, stagedAt: nil,
        latestErrorCategory: error == nil ? nil : .schema, latestErrorMessage: error,
        latestErrorAt: nil
      )
    }
    let details = VerseLibraryRuntime.failureDetails(for: [
      change("a", "Video", error: "Missing field"),
      change("b", "Video", error: "Missing field"),
      change("c", "Transcript", error: "Missing field"),
      change("d", "Playlist", error: nil),
    ])
    #expect(details == [
      "Transcript · save · schema — Missing field",
      "Video · save · schema — Missing field",
    ])
  }

  @Test
  func schemaSeparatesContentFromDeviceState() throws {
    let schema = try VerseDataSchema.make()
    #expect(schema.registrations.count == 8)
    #expect(schema.registrations.allSatisfy { $0.descriptor.zoneDomain == "verse-library" })
    let video = VideoItem(videoID: "stable", url: "https://youtube.com/watch?v=stable")
    video.downloadedFileName = "/device-only/movie.mp4"
    video.downloadState = DownloadStateEntity(
      streamURL: "https://signed.example/token",
      fileExtension: "mp4"
    )
    let snapshot = try VideoItem.cloudModelRegistration.makeSnapshot(from: video)
    #expect(snapshot.fields["downloadedFileName"] == nil)
    #expect(snapshot.fields["downloadState"] == nil)
    #expect(snapshot.fields["transcriptData"] == nil)
    #expect(snapshot.fields["position"] == nil)
    let remote = try #require(VideoItem.cloudModelRegistration.materialize(snapshot) as? VideoItem)
    #expect(remote.id == video.id)
    #expect(remote.downloadedFileURL == nil)
    #expect(remote.downloadState == nil)
    #expect(schema.registrations.filter { !$0.assets.isEmpty }.count == 2)
  }

  @Test
  func localMediaPathsDoNotPersistSandboxIdentity() {
    let video = VideoItem(videoID: "relative-path", url: "url")
    let file = URL.homeDirectory.appendingPathComponent("Documents/cache.mp4")
    video.downloadedFileURL = file
    #expect(video.downloadedFileName == "Documents/cache.mp4")
    #expect(video.downloadedFileURL?.path == file.path)
  }

  @Test
  func stableUpsertPreservesRelationshipsAndLocalCache() throws {
    let fixture = try Fixture()
    defer { fixture.removeFiles() }
    let content = fixture.library.content
    let item = try fixture.video()
    let playlist = try content.createPlaylist(name: "Study")
    try content.addVideo(item, to: playlist)
    try content.toggleSubtitleBookmark(video: item, cue: cue("hello"))
    try content.store.transaction { _ in item.downloadedFileName = "/local/cache.mp4" }
    let again = try content.upsertYouTube(
      videoID: item.videoID,
      url: "updated",
      title: "Updated",
      author: nil,
      thumbnailURL: nil
    )
    #expect(again === item)
    #expect(again.subtitleBookmarks.count == 1)
    #expect(playlist.videos.map(\.id) == [item.id])
    #expect(again.downloadedFileName == "/local/cache.mp4")
    #expect(
      try content.store.modelContainer.mainContext.fetchCount(FetchDescriptor<VideoItem>()) == 1
    )
    #expect(VideoItem(videoID: item.videoID, url: "other").id == item.id)
  }

  @Test
  func offlineWritesAndAssetsSurviveReopening() throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let subtitle = Subtitle([cue("durable")])
    var identity: UUID?
    do {
      let library = try VerseLibraryRuntime(rootURL: root, syncEnabled: false)
      let video = try library.content.upsertYouTube(
        videoID: "offline",
        url: "url",
        title: nil,
        author: nil,
        thumbnailURL: nil
      )
      identity = video.id
      try library.content.updateCachedSubtitles(videoID: video.videoID, subtitles: subtitle)
      try library.content.updatePlaybackPosition(videoID: video.videoID, position: 12)
      #expect(library.observation.pendingAssetTransferCount == 1)
      #expect(try library.content.store.pendingMutationCount() == 3)
    }
    let reopened = try VerseLibraryRuntime(rootURL: root, syncEnabled: false)
    let video = try #require(try reopened.content.findItem(videoID: "offline"))
    #expect(video.id == identity)
    #expect(video.cachedSubtitles == subtitle)
    #expect(video.lastPlaybackPosition == 12)
    #expect(try reopened.content.store.pendingMutationCount() == 3)
    #expect(reopened.observation.pendingAssetTransferCount == 1)
  }

  @Test
  func deletionEnqueuesEveryChildIncludingUnresolvedRelationships() throws {
    let fixture = try Fixture()
    defer { fixture.removeFiles() }
    let content = fixture.library.content
    let video = VideoItem(videoID: "video", url: "url")
    let playlist = Playlist(name: "Study")
    let bookmark = SubtitleBookmark(cue: cue("bookmark"), video: video)
    try content.store.transaction { transaction in
      transaction.modelContext.insert(video)
      transaction.modelContext.insert(playlist)
      transaction.modelContext.insert(PlaylistEntry(playlist: playlist, video: video, order: 0))
      transaction.modelContext.insert(bookmark)
      transaction.modelContext.insert(TranscriptDocument(video: video))
      transaction.modelContext.insert(PlaybackProgress(video: video, position: 42))
    }
    let childID = try #require(video.subtitleBookmarks.first?.id.uuidString)
    try content.store.transaction { _ in video.subtitleBookmarks.first?.video = nil }
    try content.deleteHistoryItems([video])
    let mutations = try content.store.pendingMutations()
    #expect(mutations.filter { $0.kind == .delete }.count == 5)
    #expect(mutations.contains { $0.recordName == childID && $0.kind == .delete })
    #expect(try content.findItem(videoID: "video") == nil)
    #expect(playlist.videos.isEmpty)
    #expect(fixture.library.observation.pendingAssetTransferCount == 0)
  }

  @Test
  func playlistAndSessionDeletionIncludeChildren() throws {
    let fixture = try Fixture()
    defer { fixture.removeFiles() }
    let content = fixture.library.content
    let video = try fixture.video()
    let playlist = try content.createPlaylist(name: "Study")
    try content.addVideos([video, video], to: playlist)
    #expect(playlist.entries.count == 1)
    try content.deletePlaylist(playlist)
    let session = try fixture.library.sessions.createSession(title: "Live")
    try fixture.library.sessions.addEntry(to: session, text: "hello")
    try fixture.library.sessions.deleteSession(session)
    #expect(try content.store.pendingMutations().filter { $0.kind == .delete }.count == 4)
    #expect(try content.findItem(videoID: "video") != nil)
  }

  @Test
  func playbackCanStillFillMissingDurationsAndUpdateYouTubeDurations() throws {
    let fixture = try Fixture()
    defer { fixture.removeFiles() }
    let content = fixture.library.content
    let video = try fixture.video()
    let item = VideoItem(videoID: "import", url: "", source: .importedFile)
    try content.store.transaction { $0.modelContext.insert(item) }
    for entry in [item, video] {
      try content.updatePlaybackPosition(videoID: entry.videoID, position: 6, duration: .nan)
      #expect(entry.duration == nil)
      try content.updatePlaybackPosition(videoID: entry.videoID, position: 6, duration: 12)
      #expect(entry.duration == 12)
    }
    let identity = content.playbackIdentity(for: video)
    try content.store.transaction { _ in video.downloadedFileName = "download.mp4" }
    #expect(content.playbackIdentity(for: video) == identity)
    try content.updatePlaybackPosition(videoID: video.videoID, position: 6, duration: 13)
    #expect(video.duration == 13)
  }

  @Test
  func localDownloadChangesNeverEnterOutbox() throws {
    let fixture = try Fixture()
    defer { fixture.removeFiles() }
    let content = fixture.library.content
    let video = try fixture.video()
    let pending = try content.store.pendingMutationCount()
    try content.store.transaction { transaction in
      let state = DownloadStateEntity(
        streamURL: "https://temporary.invalid/token",
        fileExtension: "mp4"
      )
      transaction.modelContext.insert(state)
      video.downloadState = state
      video.downloadedFileName = "/device-only/cache.mp4"
    }
    try content.deleteLocalVideo(for: video)
    #expect(try content.store.pendingMutationCount() == pending)
    #expect(video.downloadedFileName == nil)
    #expect(video.downloadState != nil)
  }

  @Test
  func playingAnImportDoesNotWriteStaleMetadataToTheOutbox() throws {
    let fixture = try Fixture()
    defer { fixture.removeFiles() }
    let content = fixture.library.content
    let item = VideoItem(videoID: "import", url: "", title: "Older title", source: .importedFile)
    item.duration = 22.067
    try content.store.transaction { $0.modelContext.insert(item) }

    // A rounded value from another device and a genuinely different cut both
    // belong to the file that *that* player opened, not the server's record.
    for duration in [22.066666667, 26.28] {
      try content.updatePlaybackPosition(videoID: item.videoID, position: 9, duration: duration)
      #expect(item.duration == 22.067)
      #expect(item.lastPlaybackPosition == 9)
      #expect(try content.store.pendingMutations().map(\.recordType) == ["VersePlaybackProgress"])
    }
  }

  @Test
  func failedTransactionDoesNotPersistContentOrOutbox() throws {
    enum Failure: Error { case intentional }
    let fixture = try Fixture()
    defer { fixture.removeFiles() }
    let video = try fixture.video()
    let store = fixture.library.content.store
    let previous = video.title
    let pending = try store.pendingMutationCount()
    #expect(throws: Failure.self) {
      try store.transaction { transaction in
        video.title = "Do not save"
        try transaction.synchronize(video)
        try transaction.insert(Playlist(name: "Do not save"))
        throw Failure.intentional
      }
    }
    let persisted = try ModelContext(store.modelContainer).fetch(FetchDescriptor<VideoItem>())
    #expect(persisted.first?.title == previous)
    #expect(try store.pendingMutationCount() == pending)
    #expect(try store.modelContainer.mainContext.fetchCount(FetchDescriptor<Playlist>()) == 0)
  }

  @Test
  func offlineCanonicalDeletionStillTargetsOtherDevices() throws {
    let fixture = try Fixture()
    defer { fixture.removeFiles() }
    let video = try fixture.video()
    let name = video.id.uuidString
    try fixture.library.content.deleteHistoryItems([video])
    let pending = try fixture.library.content.store.pendingMutations()
    #expect(pending.contains { $0.recordName == name && $0.kind == .delete })
  }

  @Test
  func failedAssetStagingRestoresVisibleTranscript() throws {
    let fixture = try Fixture()
    defer { fixture.removeFiles() }
    let video = try fixture.video()
    let content = fixture.library.content
    let original = Subtitle([cue("before")])
    try content.updateCachedSubtitles(videoID: video.videoID, subtitles: original)
    let revision = video.transcript?.revision
    let transfers = fixture.root.appendingPathComponent("Sync/asset-transfers")
    let backup = fixture.root.appendingPathComponent("asset-backup")
    try FileManager.default.moveItem(at: transfers, to: backup)
    try Data().write(to: transfers)
    defer {
      try? FileManager.default.removeItem(at: transfers)
      try? FileManager.default.moveItem(at: backup, to: transfers)
    }
    #expect(throws: (any Error).self) {
      try content.updateEditedSubtitles(video: video, subtitles: Subtitle([cue("after")]))
    }
    #expect(video.cachedSubtitles == original)
    #expect(video.transcript?.revision == revision)
    let persisted = try ModelContext(fixture.library.modelContainer).fetch(
      FetchDescriptor<VideoItem>()
    )
    #expect(persisted.first?.cachedSubtitles == original)
    #expect(try content.store.pendingMutationCount() == 2)
  }

  @Test
  func incomingTranscriptInvalidatesDecodedCacheWithoutEchoingWrites() async throws {
    let fixture = try Fixture()
    defer { fixture.removeFiles() }
    let video = try fixture.video()
    let content = fixture.library.content
    try content.updateCachedSubtitles(videoID: video.videoID, subtitles: Subtitle([cue("before")]))
    #expect(video.cachedSubtitles?.cues.first?.text == "before")
    let document = try #require(video.transcript)
    let pending = try content.store.pendingMutationCount()
    let incoming = fixture.root.appendingPathComponent("incoming.json")
    try JSONEncoder().encode(Subtitle([cue("after")])).write(to: incoming)
    let reference = CloudDataAssetReference(
      storeID: VerseLibraryRuntime.storeID,
      recordType: "VerseTranscript",
      recordName: document.id.uuidString,
      fieldKey: "document",
      localIdentifier: document.documentAsset.localIdentifier
    )
    try await fixture.library.media.install(reference, action: .replace(packageFileURL: incoming))
    #expect(video.cachedSubtitles?.cues.first?.text == "after")
    #expect(try content.store.pendingMutationCount() == pending)
    try await fixture.library.media.install(reference, action: .remove)
    #expect(video.cachedSubtitles == nil)
  }

  @Test
  func originalMediaStagesAndInstallsOnAnotherLibrary() async throws {
    let first = try Fixture()
    let second = try Fixture()
    defer {
      first.removeFiles()
      second.removeFiles()
    }
    let source = first.root.appendingPathComponent("source.m4a")
    let bytes = Data("original media fixture".utf8)
    try bytes.write(to: source)
    let item = try await first.library.content.importMedia(
      from: source,
      title: "Original",
      kind: .audio,
      duration: 3
    )
    #expect(first.library.observation.pendingAssetTransferCount == 1)
    let snapshot = try VideoItem.cloudModelRegistration.makeSnapshot(from: item)
    let remote = try #require(VideoItem.cloudModelRegistration.materialize(snapshot) as? VideoItem)
    try second.library.content.store.transaction { $0.modelContext.insert(remote) }
    #expect(remote.downloadedFileURL == nil)
    let reference = CloudDataAssetReference(
      storeID: VerseLibraryRuntime.storeID,
      recordType: "VerseVideo",
      recordName: remote.id.uuidString,
      fieldKey: "original",
      localIdentifier: remote.originalAsset.localIdentifier
    )
    let content = second.library.content
    let waiting = content.playbackIdentity(for: remote)
    try await second.library.media.install(reference, action: .replace(packageFileURL: source))
    let changed = Mutex(false)
    let active = withObservationTracking {
      content.playbackIdentity(for: remote)
    } onChange: {
      changed.withLock { $0 = true }
    }
    let originalURL = try #require(remote.downloadedFileURL)
    #expect(active != waiting)
    try await second.library.media.install(reference, action: .replace(packageFileURL: source))
    #expect(try Data(contentsOf: originalURL) == bytes)
    #expect(content.playbackIdentity(for: remote) == active)
    #expect(!changed.withLock { $0 })

    // Keep the path, record ID and byte count unchanged.
    let replacement = Data(bytes.reversed())
    try replacement.write(to: source)
    try await second.library.media.install(reference, action: .replace(packageFileURL: source))
    #expect(remote.downloadedFileURL == originalURL)
    #expect(try Data(contentsOf: originalURL) == replacement)
    #expect(content.playbackIdentity(for: remote) != active)
    #expect(changed.withLock { $0 })
    #expect(try second.library.content.store.pendingMutationCount() == 0)
    try second.library.content.deleteLocalVideo(for: remote)
    #expect(remote.downloadedFileURL != nil)
    let installedFile = try #require(remote.downloadedFileURL)
    try second.library.content.store.transaction { $0.modelContext.delete(remote) }
    try await second.library.media.install(reference, action: .remove)
    #expect(!FileManager.default.fileExists(atPath: installedFile.path))
    #expect(throws: VerseLibraryError.self) {
      try first.library.media.fileURL(for: "../original.m4a")
    }
  }

  @Test
  func absentOriginalAssetDoesNotRemoveYouTubeCache() async throws {
    let fixture = try Fixture()
    defer { fixture.removeFiles() }
    let item = try fixture.video()
    try fixture.library.content.store.transaction { _ in
      item.downloadedFileName = "/local/youtube.mp4"
    }
    let reference = CloudDataAssetReference(
      storeID: VerseLibraryRuntime.storeID,
      recordType: "VerseVideo",
      recordName: item.id.uuidString,
      fieldKey: "original",
      localIdentifier: item.originalAsset.localIdentifier
    )
    try await fixture.library.media.install(reference, action: .remove)
    #expect(item.downloadedFileName == "/local/youtube.mp4")
  }

  @Test
  func failedOpenPreservesNewStore() throws {
    let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = root.appendingPathComponent("Library.store")
    let bytes = Data("not a sqlite database".utf8)
    try bytes.write(to: store)
    #expect(throws: (any Error).self) { try VerseLibraryRuntime(rootURL: root, syncEnabled: false) }
    #expect(try Data(contentsOf: store) == bytes)
  }

  private func cue(_ text: String) -> Subtitle.Cue {
    .init(id: 1, startTime: 0, endTime: 2, text: text)
  }

  @MainActor
  private struct Fixture {
    let root: URL
    let library: VerseLibraryRuntime

    init() throws {
      root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      library = try VerseLibraryRuntime(rootURL: root, inMemory: true, syncEnabled: false)
    }

    func video() throws -> VideoItem {
      try library.content.upsertYouTube(
        videoID: "video",
        url: "url",
        title: "Video",
        author: nil,
        thumbnailURL: nil
      )
    }

    func removeFiles() {
      try? FileManager.default.removeItem(at: root)
    }
  }
}
