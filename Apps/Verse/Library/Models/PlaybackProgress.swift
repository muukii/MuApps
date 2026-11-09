import CloudKitData
import Foundation
import SwiftData

@Model
@CloudSynced(recordType: "VersePlaybackProgress", zoneDomain: "verse-library")
public final class PlaybackProgress {

  @Attribute(.unique)
  @CloudRecordName
  public internal(set) var id: UUID

  @CloudRelationship(
    "videoID",
    target: VideoItem.self,
    local: \PlaybackProgress.video,
    requirement: .eventuallyRequired
  )
  var videoRecordName: String

  @Relationship
  public internal(set) var video: VideoItem? = nil

  @CloudField("position")
  public internal(set) var position: Double?

  @CloudField("playedAt")
  public internal(set) var playedAt: Date

  init(video: VideoItem, position: Double?) {
    self.id = VerseRecordIdentity.make("progress:\(video.id.uuidString)")
    self.videoRecordName = video.id.uuidString
    self.video = video
    self.position = position
    self.playedAt = Date()
  }

}
