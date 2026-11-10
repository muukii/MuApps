import CloudKitData
import Foundation
import SwiftData
import TypedIdentifier

public nonisolated enum VideoItemSource: String, Codable, Sendable {
  case youtube
  case importedFile
}

public nonisolated enum ImportedMediaKind: String, Codable, Sendable {
  case audio
  case video
}

@Model
@CloudSynced(recordType: "VerseVideo", zoneDomain: "verse-library")
public final class VideoItem: TypedIdentifiable {

  public typealias TypedIdentifierRawValue = UUID

  @Attribute(.unique)
  @CloudRecordName
  public internal(set) var id: UUID

  @CloudField("videoID")
  public internal(set) var _videoID: String

  @CloudField("url")
  public internal(set) var url: String

  @CloudField("title")
  public internal(set) var title: String?

  @CloudField("author")
  public internal(set) var author: String?

  @CloudField("thumbnailURL")
  public internal(set) var thumbnailURL: String?

  @CloudField("createdAt")
  public internal(set) var timestamp: Date

  @CloudField("source")
  var sourceRawValue: String

  @CloudField("mediaKind")
  var mediaKindRawValue: String?

  @CloudField("fileExtension")
  public internal(set) var originalFileExtension: String?

  @CloudField("sortOrder")
  public internal(set) var sortOrder: String?

  @CloudField("duration")
  public internal(set) var duration: Double?

  @CloudLocal
  public var downloadedFileName: String? = nil

  @Relationship(deleteRule: .cascade, inverse: \DownloadStateEntity.videoItem)
  public var downloadState: DownloadStateEntity? = nil

  @Relationship(inverse: \SubtitleBookmark.video)
  public internal(set) var subtitleBookmarks: [SubtitleBookmark] = []

  @Relationship(inverse: \PlaylistEntry.video)
  public internal(set) var playlistEntries: [PlaylistEntry] = []

  @Relationship(inverse: \TranscriptDocument.video)
  public internal(set) var transcripts: [TranscriptDocument] = []

  @Relationship(inverse: \PlaybackProgress.video)
  public internal(set) var playbackProgress: [PlaybackProgress] = []

  @CloudAsset("original")
  public var originalAsset: CloudAssetSlot {
    .init(localIdentifier: "\(id.uuidString)/original.\(originalFileExtension ?? "media")")
  }

  public var typedID: TypedID {
    .init(id)
  }
  public var videoID: YouTubeContentID {
    .init(rawValue: _videoID)
  }
  public var source: VideoItemSource {
    VideoItemSource(rawValue: sourceRawValue) ?? .youtube
  }
  public var importedMediaKind: ImportedMediaKind? {
    mediaKindRawValue.flatMap(ImportedMediaKind.init(rawValue:))
  }
  public var isAudioOnly: Bool {
    importedMediaKind == .audio
  }
  public var isYouTubeSource: Bool {
    source == .youtube
  }
  public var hasActiveDownload: Bool {
    downloadState != nil
  }
  public var hasLocalFile: Bool {
    downloadedFileName != nil
  }
  public var isDownloaded: Bool {
    isYouTubeSource && hasLocalFile
  }
  public var downloadedFileURL: URL? {
    get {
      downloadedFileName.map { URL(fileURLWithPath: $0, relativeTo: .homeDirectory) }
    }
    set {
      downloadedFileName = newValue.map { url in
        let home = URL.homeDirectory.path + "/"
        if url.path.hasPrefix(home) {
          return String(url.path.dropFirst(home.count))
        }
        return url.path
      }
    }
  }
  public var playlists: [Playlist] {
    playlistEntries.compactMap(\.playlist)
  }
  public var transcript: TranscriptDocument? {
    transcripts.first
  }
  public var transcriptData: Data? {
    transcript?.contents
  }
  public var cachedSubtitles: Subtitle? {
    transcript?.subtitles
  }
  public var lastPlaybackPosition: Double? {
    playbackProgress.first?.position
  }
  public var lastPlayedTime: Date? {
    playbackProgress.first?.playedAt
  }

  public init(
    videoID: YouTubeContentID,
    url: String,
    title: String? = nil,
    author: String? = nil,
    thumbnailURL: String? = nil,
    source: VideoItemSource = .youtube,
    importedMediaKind: ImportedMediaKind? = nil
  ) {
    switch source {
    case .youtube:
      self.id = VerseRecordIdentity.make("youtube:\(videoID.rawValue)")
    case .importedFile:
      self.id = UUID()
    }
    self._videoID = videoID.rawValue
    self.url = url
    self.title = title
    self.author = author
    self.thumbnailURL = thumbnailURL
    self.timestamp = Date()
    self.sourceRawValue = source.rawValue
    self.mediaKindRawValue = importedMediaKind?.rawValue
  }

}
