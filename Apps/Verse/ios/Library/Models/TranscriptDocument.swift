import CloudKitData
import Foundation
import SwiftData

@Model
@CloudSynced(recordType: "VerseTranscript", zoneDomain: "verse-library")
public final class TranscriptDocument {

  @Attribute(.unique)
  @CloudRecordName
  public internal(set) var id: UUID

  @CloudRelationship(
    "videoID",
    target: VideoItem.self,
    local: \TranscriptDocument.video,
    requirement: .eventuallyRequired
  )
  var videoRecordName: String

  @Relationship
  public internal(set) var video: VideoItem? = nil

  @CloudField("revision")
  public internal(set) var revision: String

  @CloudField("updatedAt")
  public internal(set) var updatedAt: Date

  @CloudLocal
  public internal(set) var contents: Data? = nil

  @Transient private var decodedContents: Data? = nil
  @Transient private var decodedSubtitles: Subtitle? = nil

  @CloudAsset("document")
  public var documentAsset: CloudAssetSlot {
    .init(localIdentifier: "\(id.uuidString)/transcript.json")
  }

  public var subtitles: Subtitle? {
    guard let contents else {
      return nil
    }
    if decodedContents != contents {
      decodedSubtitles = try? JSONDecoder().decode(Subtitle.self, from: contents)
      decodedContents = contents
    }
    return decodedSubtitles
  }

  init(video: VideoItem) {
    self.id = VerseRecordIdentity.make("transcript:\(video.id.uuidString)")
    self.videoRecordName = video.id.uuidString
    self.video = video
    self.revision = UUID().uuidString
    self.updatedAt = Date()
  }

}
