import CloudKitData
import Foundation
import SwiftData

//
//  PlaylistEntry.swift
//  YouTubeSubtitle
//

// MARK: - Playlist Entry (Join Table)

/// Intermediate entity for many-to-many relationship between Playlist and VideoItem.
/// Stores order and metadata for each video in a playlist.
@Model
@CloudSynced(recordType: "VersePlaylistEntry", zoneDomain: "verse-library")
public final class PlaylistEntry {

  @Attribute(.unique)
  @CloudRecordName
  public internal(set) var id: UUID = UUID()

  /// Order of the video in the playlist (0-based)
  @CloudField("order")
  public internal(set) var order: Int = 0

  /// When this video was added to the playlist
  @CloudField("addedAt")
  public internal(set) var addedAt: Date = Date()

  // MARK: - Relationships

  @CloudRelationship(
    "playlistID",
    target: Playlist.self,
    local: \PlaylistEntry.playlist,
    requirement: .eventuallyRequired
  )
  var playlistRecordName: String

  @Relationship
  public internal(set) var playlist: Playlist? = nil
  @CloudRelationship(
    "videoID",
    target: VideoItem.self,
    local: \PlaylistEntry.video,
    requirement: .eventuallyRequired
  )
  var videoRecordName: String

  @Relationship
  public internal(set) var video: VideoItem? = nil

  // MARK: - Init

  public init(playlist: Playlist, video: VideoItem, order: Int) {
    self.id = VerseRecordIdentity.make("entry:\(playlist.id.uuidString):\(video.id.uuidString)")
    self.playlistRecordName = playlist.id.uuidString
    self.videoRecordName = video.id.uuidString
    self.playlist = playlist
    self.video = video
    self.order = order
    self.addedAt = Date()
  }
}
