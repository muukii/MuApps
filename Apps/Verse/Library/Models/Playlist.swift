import CloudKitData
import Foundation
import SwiftData

//
//  Playlist.swift
//  YouTubeSubtitle
//

// MARK: - Playlist

@Model
@CloudSynced(recordType: "VersePlaylist", zoneDomain: "verse-library")
public final class Playlist {

  @Attribute(.unique)
  @CloudRecordName
  public internal(set) var id: UUID = UUID()
  @CloudField("name")
  public internal(set) var name: String = ""
  @CloudField("createdAt")
  public internal(set) var createdAt: Date = Date()
  @CloudField("updatedAt")
  public internal(set) var updatedAt: Date = Date()

  // MARK: - Relationships

  @Relationship(inverse: \PlaylistEntry.playlist)
  public internal(set) var entries: [PlaylistEntry] = []

  // MARK: - Computed Properties

  public var videoCount: Int {
    entries.count
  }

  public var videos: [VideoItem] {
    entries
      .sorted { ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString) }
      .compactMap { $0.video }
  }

  // MARK: - Init

  public init(name: String) {
    self.id = UUID()
    self.name = name
    self.createdAt = Date()
    self.updatedAt = Date()
  }
}
