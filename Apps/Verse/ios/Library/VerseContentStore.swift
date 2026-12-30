import CloudKitDataStack
import Foundation
import Observation
import SwiftData

@MainActor
@Observable
public final class VerseContentStore {

  let store: CloudDataStore
  private let media: VerseMediaStore
  private var modelContext: ModelContext {
    store.modelContainer.mainContext
  }

  init(store: CloudDataStore, media: VerseMediaStore) {
    self.store = store
    self.media = media
  }

  @discardableResult
  public func upsertYouTube(
    videoID: YouTubeContentID,
    url: String,
    title: String?,
    author: String?,
    thumbnailURL: String?
  ) throws -> VideoItem {
    try store.transaction { transaction in
      let item = try findItem(videoID: videoID) ?? VideoItem(videoID: videoID, url: url)
      item.url = url
      item.title = title ?? item.title
      item.author = author ?? item.author
      item.thumbnailURL = thumbnailURL ?? item.thumbnailURL
      item.timestamp = Date()
      item.sortOrder = try sortOrderForNewHistoryItem()
      if item.modelContext == nil {
        try transaction.insert(item)
      } else {
        try transaction.synchronize(item)
      }
      try rebalanceIfNeeded(transaction)
      return item
    }
  }

  @discardableResult
  public func importMedia(
    from source: URL,
    title: String,
    kind: ImportedMediaKind,
    duration: Double?,
    importKey: String? = nil
  ) async throws -> VideoItem {
    let item = VideoItem(
      videoID: .init(importKey.map { "local-study-\($0)" } ?? "local-\(UUID().uuidString)"),
      url: "",
      title: title,
      source: .importedFile,
      importedMediaKind: kind
    )
    let ext = source.pathExtension.lowercased()
    if !ext.isEmpty, ext.count <= 16,
      ext.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
    {
      item.originalFileExtension = ext
    } else {
      item.originalFileExtension = "media"
    }
    item.duration = duration
    let file = try await media.importOriginal(from: source, for: item)
    item.downloadedFileURL = file
    do {
      let prepared = try await store.prepareAssetReplacement(
        for: item,
        at: \VideoItem.originalAsset
      )
      try store.transaction { transaction in
        item.sortOrder = try sortOrderForNewHistoryItem()
        try transaction.insert(item)
        try transaction.replaceAsset(item, at: \VideoItem.originalAsset, with: prepared)
        try rebalanceIfNeeded(transaction)
      }
      return item
    } catch {
      try? FileManager.default.removeItem(at: file)
      throw error
    }
  }

  public func rename(_ item: VideoItem, to title: String) throws {
    try store.transaction { transaction in
      item.title = title
      try transaction.synchronize(item)
    }
  }

  public func deleteHistoryItems(_ items: [VideoItem]) throws {
    let files = items.compactMap(\.downloadedFileURL)
    try store.transaction { transaction in
      for item in items {
        let name = item.id.uuidString
        for child in try modelContext.fetch(
          FetchDescriptor<SubtitleBookmark>(
            predicate: #Predicate { $0.videoRecordName == name }
          )
        ) { try transaction.deleteFromLibrary(child) }
        for child in try modelContext.fetch(
          FetchDescriptor<PlaylistEntry>(
            predicate: #Predicate { $0.videoRecordName == name }
          )
        ) { try transaction.deleteFromLibrary(child) }
        for child in try modelContext.fetch(
          FetchDescriptor<TranscriptDocument>(
            predicate: #Predicate { $0.videoRecordName == name }
          )
        ) { try transaction.deleteFromLibrary(child) }
        for child in try modelContext.fetch(
          FetchDescriptor<PlaybackProgress>(
            predicate: #Predicate { $0.videoRecordName == name }
          )
        ) { try transaction.deleteFromLibrary(child) }
        try transaction.deleteFromLibrary(item)
      }
    }
    for file in files {
      try? FileManager.default.removeItem(at: file)
    }
  }

  public func deleteLocalVideo(for item: VideoItem) throws {
    guard item.isYouTubeSource, let file = item.downloadedFileURL else {
      return
    }
    try store.transaction { _ in item.downloadedFileName = nil }
    if FileManager.default.fileExists(atPath: file.path) {
      try FileManager.default.removeItem(at: file)
    }
  }

  public func allVideos() throws -> [VideoItem] {
    try modelContext.fetch(FetchDescriptor<VideoItem>())
  }

  public func findItem(videoID: YouTubeContentID) throws -> VideoItem? {
    let raw = videoID.rawValue
    return try modelContext.fetch(
      FetchDescriptor<VideoItem>(predicate: #Predicate { $0._videoID == raw })
    ).first
  }

  public func updateCachedSubtitles(videoID: YouTubeContentID, subtitles: Subtitle) throws {
    guard let item = try findItem(videoID: videoID) else {
      throw VerseLibraryError.itemNotFound
    }
    try updateEditedSubtitles(video: item, subtitles: subtitles)
  }

  public func updateEditedSubtitles(video: VideoItem, subtitles: Subtitle) throws {
    let data = try JSONEncoder().encode(subtitles)
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try data.write(to: file, options: .atomic)
    defer { try? FileManager.default.removeItem(at: file) }
    let previousDocuments = video.transcripts
    let previousData = video.transcriptData
    let previousRevision = video.transcript?.revision
    let previousUpdate = video.transcript?.updatedAt
    let previousBookmarks = video.subtitleBookmarks
    let bookmarkValues = previousBookmarks.map { ($0, $0.startTime, $0.endTime, $0.text) }
    do {
      try store.transaction { transaction in
        let document = video.transcript ?? TranscriptDocument(video: video)
        document.contents = data
        document.revision = UUID().uuidString
        document.updatedAt = Date()
        if document.modelContext == nil {
          try transaction.insert(document)
        }
        try transaction.replaceAsset(
          document,
          at: \TranscriptDocument.documentAsset,
          copyingFileAt: file
        )

        let bookmarks = video.subtitleBookmarks.sorted {
          ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString)
        }
        var retained: Set<Subtitle.Cue.ID> = []
        for bookmark in bookmarks {
          guard let cue = subtitles.cues.first(where: { bookmark.matches($0) }) else {
            continue
          }
          if retained.insert(cue.id).inserted {
            bookmark.retarget(to: cue)
            try transaction.synchronize(bookmark)
          } else {
            try transaction.deleteFromLibrary(bookmark)
          }
        }
      }
    } catch {
      // SwiftData rollback preserves durable state but can leave live property caches changed.
      video.transcripts = previousDocuments
      if let document = previousDocuments.first, let previousRevision, let previousUpdate {
        document.contents = previousData
        document.revision = previousRevision
        document.updatedAt = previousUpdate
      }
      video.subtitleBookmarks = previousBookmarks
      for (bookmark, start, end, text) in bookmarkValues {
        bookmark.startTime = start
        bookmark.endTime = end
        bookmark.text = text
      }
      modelContext.rollback()
      throw error
    }
  }

  public func toggleSubtitleBookmark(video: VideoItem, cue: Subtitle.Cue) throws {
    try store.transaction { transaction in
      if let existing = video.subtitleBookmarks.first(where: { $0.matches(cue) }) {
        try transaction.deleteFromLibrary(existing)
      } else {
        try transaction.insert(SubtitleBookmark(cue: cue, video: video))
      }
    }
  }

  public func deleteSubtitleBookmark(_ bookmark: SubtitleBookmark) throws {
    try store.transaction { try $0.deleteFromLibrary(bookmark) }
  }

  /// An imported file can change in place while its history item stays the same.
  /// YouTube cache changes are handled by the player's source switcher.
  public nonisolated struct PlaybackIdentity: Hashable, Sendable {
    let itemID: UUID
    let fileName: String?
    let originalRevision: UUID?
  }

  public func playbackIdentity(for item: VideoItem) -> PlaybackIdentity {
    PlaybackIdentity(
      itemID: item.id,
      fileName: item.isYouTubeSource ? nil : item.downloadedFileName,
      originalRevision: item.isYouTubeSource ? nil : media.originalRevisions[item.id]
    )
  }

  public func updatePlaybackPosition(
    videoID: YouTubeContentID,
    position: Double?,
    duration: Double? = nil
  ) throws {
    try store.transaction { transaction in
      guard let item = try findItem(videoID: videoID) else {
        throw VerseLibraryError.itemNotFound
      }
      let progress =
        item.playbackProgress.first ?? PlaybackProgress(video: item, position: position)
      progress.position = position
      progress.playedAt = Date()
      if progress.modelContext == nil {
        try transaction.insert(progress)
      } else {
        try transaction.synchronize(progress)
      }
      // Sending the parent record on resume can revert another device's title,
      // thumbnail and duration. Imports already carry their own media metadata.
      if let duration, duration.isFinite, duration > 0,
        item.duration != duration, item.isYouTubeSource || item.duration == nil
      {
        item.duration = duration
        try transaction.synchronize(item)
      }
    }
  }

  @discardableResult
  public func createPlaylist(name: String) throws -> Playlist {
    try store.transaction { transaction in
      let playlist = Playlist(name: name)
      try transaction.insert(playlist)
      return playlist
    }
  }

  public func updatePlaylist(_ playlist: Playlist, name: String) throws {
    try store.transaction { transaction in
      playlist.name = name
      playlist.updatedAt = Date()
      try transaction.synchronize(playlist)
    }
  }

  public func deletePlaylist(_ playlist: Playlist) throws {
    try store.transaction { transaction in
      let name = playlist.id.uuidString
      for child in try modelContext.fetch(
        FetchDescriptor<PlaylistEntry>(
          predicate: #Predicate { $0.playlistRecordName == name }
        )
      ) { try transaction.deleteFromLibrary(child) }
      try transaction.deleteFromLibrary(playlist)
    }
  }

  @discardableResult
  public func addVideo(_ video: VideoItem, to playlist: Playlist) throws -> Bool {
    try addVideos([video], to: playlist) == 1
  }

  @discardableResult
  public func addVideos(_ videos: [VideoItem], to playlist: Playlist) throws -> Int {
    try store.transaction { transaction in
      var known = Set(playlist.entries.map(\.videoRecordName))
      var order = (playlist.entries.map(\.order).max() ?? -1) + 1
      var count = 0
      for video in videos where known.insert(video.id.uuidString).inserted {
        try transaction.insert(PlaylistEntry(playlist: playlist, video: video, order: order))
        order += 1
        count += 1
      }
      if count > 0 {
        playlist.updatedAt = Date()
        try transaction.synchronize(playlist)
      }
      return count
    }
  }

  public func removeVideo(_ video: VideoItem, from playlist: Playlist) throws {
    try store.transaction { transaction in
      guard let entry = playlist.entries.first(where: { $0.videoRecordName == video.id.uuidString })
      else { return }
      try transaction.deleteFromLibrary(entry)
      playlist.updatedAt = Date()
      try transaction.synchronize(playlist)
    }
  }

  public func reorderVideos(in playlist: Playlist, from source: IndexSet, to destination: Int)
    throws
  {
    try store.transaction { transaction in
      var entries = playlist.entries.sorted {
        ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString)
      }
      guard source.allSatisfy({ entries.indices.contains($0) }),
        (0...entries.count).contains(destination)
      else { return }
      let moving = source.map { entries[$0] }
      for index in source.sorted().reversed() {
        entries.remove(at: index)
      }
      entries.insert(contentsOf: moving, at: destination - source.filter { $0 < destination }.count)
      for (index, entry) in entries.enumerated() {
        entry.order = index
        try transaction.synchronize(entry)
      }
      playlist.updatedAt = Date()
      try transaction.synchronize(playlist)
    }
  }

  public func isVideo(_ video: VideoItem, in playlist: Playlist) -> Bool {
    playlist.entries.contains { $0.videoRecordName == video.id.uuidString }
  }

  public func initializeSortOrders() throws {
    try store.transaction { transaction in
      let items = try modelContext.fetch(
        FetchDescriptor<VideoItem>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
      )
      var key = items.compactMap(\.sortOrder).max() ?? LexoRank.initial()
      for item in items where item.sortOrder == nil {
        key = LexoRank.after(key)
        item.sortOrder = key
        try transaction.synchronize(item)
      }
      try rebalanceIfNeeded(transaction)
    }
  }

  public func moveHistoryItem(from sourceIndex: Int, to destinationIndex: Int) throws {
    try store.transaction { transaction in
      try rebalanceIfNeeded(transaction)
      var items = try orderedHistory()
      guard items.indices.contains(sourceIndex), (0...items.count).contains(destinationIndex),
        sourceIndex != destinationIndex
      else { return }
      let item = items.remove(at: sourceIndex)
      let index =
        if destinationIndex > sourceIndex { destinationIndex - 1 } else { destinationIndex }
      let before = if index > 0 { items[index - 1].sortOrder } else { nil as String? }
      let after = if index < items.count { items[index].sortOrder } else { nil as String? }
      item.sortOrder = LexoRank.between(before, after)
      try transaction.synchronize(item)
      try rebalanceIfNeeded(transaction)
    }
  }

  private func orderedHistory() throws -> [VideoItem] {
    try modelContext.fetch(FetchDescriptor<VideoItem>()).filter { $0.sortOrder != nil }
      .sorted { ($0.sortOrder ?? "", $0.id.uuidString) < ($1.sortOrder ?? "", $1.id.uuidString) }
  }

  private func rebalanceIfNeeded(_ transaction: CloudDataTransaction) throws {
    let items = try orderedHistory()
    guard LexoRank.needsRebalancing(items.compactMap(\.sortOrder)) else {
      return
    }
    for (item, key) in zip(items, LexoRank.distributeKeys(count: items.count)) {
      item.sortOrder = key
      try transaction.synchronize(item)
    }
  }

  private func sortOrderForNewHistoryItem() throws -> String {
    try orderedHistory().first?.sortOrder.map(LexoRank.before) ?? LexoRank.initial()
  }

}
