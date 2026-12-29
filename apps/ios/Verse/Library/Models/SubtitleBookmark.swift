import CloudKitData
import Foundation
import SwiftData

//
//  SubtitleBookmark.swift
//  YouTubeSubtitle
//

// MARK: - Subtitle Bookmark

/// A bookmarked subtitle cue within a video.
///
/// Stores a snapshot of the cue's text and timing so the bookmark stays
/// meaningful even if the transcript is later regenerated. Matching against
/// the currently loaded transcript uses `startTime`, which is time-anchored
/// and safer than positional cue IDs across re-transcriptions.
@Model
@CloudSynced(recordType: "VerseSubtitleBookmark", zoneDomain: "verse-library")
public final class SubtitleBookmark {

  @Attribute(.unique)
  @CloudRecordName
  public internal(set) var id: UUID = UUID()

  /// Start time of the bookmarked cue in seconds.
  @CloudField("startTime")
  public internal(set) var startTime: Double = 0

  /// End time of the bookmarked cue in seconds.
  @CloudField("endTime")
  public internal(set) var endTime: Double = 0

  /// Decoded text snapshot of the bookmarked cue.
  @CloudField("text")
  public internal(set) var text: String = ""

  @CloudField("createdAt")
  public internal(set) var createdAt: Date = Date()

  // MARK: - Relationships

  @CloudRelationship(
    "videoID",
    target: VideoItem.self,
    local: \SubtitleBookmark.video,
    requirement: .eventuallyRequired
  )
  var videoRecordName: String

  @Relationship
  public internal(set) var video: VideoItem? = nil

  // MARK: - Init

  public init(cue: Subtitle.Cue, video: VideoItem) {
    self.id = UUID()
    self.startTime = cue.startTime
    self.endTime = cue.endTime
    self.text = cue.decodedText
    self.createdAt = Date()
    self.video = video
    self.videoRecordName = video.id.uuidString
  }
}

// MARK: - Cue Matching

extension SubtitleBookmark {

  /// Whether this bookmark refers to the given cue.
  ///
  /// Matches by containment of the bookmarked cue's temporal midpoint rather
  /// than exact start-time equality: auto re-transcription replaces cues with
  /// slightly shifted timings and different segmentation, and an exact match
  /// would silently detach the bookmark from its row (and let the toggle
  /// insert near-duplicates).
  public func matches(_ cue: Subtitle.Cue) -> Bool {
    let midpoint = (startTime + endTime) / 2
    return cue.startTime <= midpoint && midpoint < cue.endTime
  }

  /// Retargets this bookmark snapshot to an edited cue.
  ///
  /// The bookmark's identity and creation date remain stable while its visible
  /// text and seek time follow the chunk that contains the original midpoint.
  public func retarget(to cue: Subtitle.Cue) {
    startTime = cue.startTime
    endTime = cue.endTime
    text = cue.decodedText
  }
}
