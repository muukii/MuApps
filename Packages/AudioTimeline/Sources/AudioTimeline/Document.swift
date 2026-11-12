import Foundation

extension AudioTimeline {

  /// Caller-owned, serializable placement of local audio files. URLs must remain accessible.
  public struct Document: Codable, Equatable, Sendable {

    public var tracks: [Track]

    public var duration: TimeInterval {
      tracks.flatMap(\.clips).map(\.end).max() ?? 0
    }

    public init(tracks: [Track] = []) {
      self.tracks = tracks
    }

    func validate() throws {
      guard Set(tracks.map(\.id)).count == tracks.count else {
        throw Failure.invalidDocument
      }
      let clips = tracks.flatMap(\.clips)
      guard Set(clips.map(\.id)).count == clips.count else {
        throw Failure.invalidDocument
      }
      for track in tracks {
        guard track.volume.isFinite, (0...1).contains(track.volume) else {
          throw Failure.invalidDocument
        }
        for clip in track.clips {
          guard clip.url.isFileURL,
            clip.position.isFinite, clip.position >= 0,
            clip.sourceStart.isFinite, clip.sourceStart >= 0,
            clip.sourceDuration.isFinite, clip.sourceDuration > 0,
            clip.timelineRate.isFinite, (0.25...4).contains(clip.timelineRate),
            clip.end.isFinite
          else {
            throw Failure.invalidDocument
          }
        }
      }
    }

  }

  public struct Track: Identifiable, Codable, Equatable, Sendable {

    public let id: UUID
    public var name: String
    public var volume: Float
    public var isMuted: Bool
    public var clips: [Clip]

    public init(
      id: UUID = UUID(),
      name: String,
      volume: Float = 1,
      isMuted: Bool = false,
      clips: [Clip] = []
    ) {
      self.id = id
      self.name = name
      self.volume = volume
      self.isMuted = isMuted
      self.clips = clips
    }

  }

  public struct Clip: Identifiable, Codable, Equatable, Sendable {

    public let id: UUID
    public var url: URL
    public var sourceStart: TimeInterval
    public var sourceDuration: TimeInterval
    public var position: TimeInterval

    /// Timeline seconds per file second. A voice captured at 0.75× has a rate of 0.75.
    public var timelineRate: Double

    public var duration: TimeInterval {
      sourceDuration * timelineRate
    }

    public var end: TimeInterval {
      position + duration
    }

    public init(
      id: UUID = UUID(),
      url: URL,
      sourceStart: TimeInterval = 0,
      sourceDuration: TimeInterval,
      position: TimeInterval = 0,
      timelineRate: Double = 1
    ) {
      self.id = id
      self.url = url
      self.sourceStart = sourceStart
      self.sourceDuration = sourceDuration
      self.position = position
      self.timelineRate = timelineRate
    }

    public func sourceTime(at position: TimeInterval) -> TimeInterval {
      sourceStart + (position - self.position) / timelineRate
    }

  }

}
