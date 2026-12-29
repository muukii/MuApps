import AVFoundation
import TypedIdentifier
import VerseLibrary

@Observable
@MainActor
final class VideoItemService {

  let content: VerseContentStore
  private let downloadManager: DownloadManager

  init(content: VerseContentStore, downloadManager: DownloadManager) {
    self.content = content
    self.downloadManager = downloadManager
  }

  func addToHistory(videoID: YouTubeContentID, url: String) async throws {
    let metadata = await VideoMetadataFetcher.fetch(videoID: videoID)
    try content.upsertYouTube(
      videoID: videoID,
      url: url,
      title: metadata.title,
      author: metadata.author,
      thumbnailURL: metadata.thumbnailURL
    )
  }

  func importMedia(from sourceURL: URL) async throws -> VideoItem.TypedID {
    guard sourceURL.startAccessingSecurityScopedResource() else {
      throw VideoItemError.fileAccessDenied
    }
    defer { sourceURL.stopAccessingSecurityScopedResource() }

    return try await insertImportedMedia(from: sourceURL)
  }

  /// Imports an app-owned staged file, such as a dropped file.
  ///
  /// Drag and drop delivers file data rather than a security-scoped URL, so
  /// ``DroppedMediaFile`` stages it in the app's temporary directory first.
  /// The library copies the file into its store; the caller discards the
  /// staged copy afterwards, whether or not the import succeeded.
  func importMedia(fromStagedFile stagedFileURL: URL) async throws -> VideoItem.TypedID {
    try await insertImportedMedia(from: stagedFileURL)
  }

  private func insertImportedMedia(from sourceURL: URL) async throws -> VideoItem.TypedID {
    let metadata = try await Task.detached(priority: .userInitiated) {
      let asset = AVURLAsset(url: sourceURL)
      let tracks = try await asset.load(.tracks)
      let isPlayable = try await asset.load(.isPlayable)
      let hasVideo = tracks.contains { $0.mediaType == .video }
      let hasAudio = tracks.contains { $0.mediaType == .audio }
      guard isPlayable, hasVideo || hasAudio else {
        throw VideoItemError.unsupportedMedia
      }
      let duration = try? await asset.load(.duration).seconds
      let kind: ImportedMediaKind = if hasVideo { .video } else { .audio }
      return (
        kind: kind,
        duration: duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
      )
    }.value
    return try await content.importMedia(
      from: sourceURL,
      title: sourceURL.deletingPathExtension().lastPathComponent,
      kind: metadata.kind,
      duration: metadata.duration
    ).typedID
  }

  func deleteHistoryItem(_ item: VideoItem) async throws {
    try await deleteHistoryItems([item])
  }

  func deleteHistoryItems(_ items: [VideoItem]) async throws {
    for item in items {
      downloadManager.cancelDownloads(for: item.videoID)
    }
    try content.deleteHistoryItems(items)
  }

  func clearAllHistory() async throws {
    let items = try content.allVideos()
    try await deleteHistoryItems(items)
  }

}

nonisolated enum VideoItemError: LocalizedError {
  case fileAccessDenied
  case unsupportedMedia

  var errorDescription: String? {
    switch self {
    case .fileAccessDenied: "Verse could not access the selected file."
    case .unsupportedMedia: "The selected file does not contain playable audio or video."
    }
  }
}
