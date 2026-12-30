import CloudKitData
import Foundation
import SwiftData
import TypedIdentifier

//
//  TranscriptionSession.swift
//  YouTubeSubtitle
//
//  Created by Claude on 2025/12/14.
//

// MARK: - Transcription Session

/// Represents a real-time transcription recording session.
/// Each session contains multiple transcription entries captured during recording.
@Model
@CloudSynced(recordType: "VerseTranscriptionSession", zoneDomain: "verse-library")
public final class TranscriptionSession: TypedIdentifiable {

  public typealias TypedIdentifierRawValue = UUID

  public var typedID: TypedIdentifier<TranscriptionSession> {
    .init(id)
  }

  // MARK: - Core Properties

  @Attribute(.unique)
  @CloudRecordName
  public internal(set) var id: UUID

  /// User-defined title for the session (optional)
  @CloudField("title")
  public internal(set) var title: String?

  /// Timestamp when the session was created
  @CloudField("createdAt")
  public internal(set) var createdAt: Date

  /// Timestamp when the session was last updated
  @CloudField("updatedAt")
  public internal(set) var updatedAt: Date

  /// Total duration of the session in seconds
  @CloudField("duration")
  public internal(set) var duration: Double

  // MARK: - Relationships

  /// Entries are deleted with explicit sync intents by the session service.
  @Relationship(inverse: \TranscriptionEntry.session)
  public internal(set) var entries: [TranscriptionEntry] = []

  // MARK: - Computed Properties

  /// Combined plain text of all entries
  public var fullText: String {
    entries
      .sorted { $0.timestamp < $1.timestamp }
      .map { $0.text }
      .joined(separator: " ")
  }

  /// Number of entries in this session
  public var entryCount: Int {
    entries.count
  }

  /// Display title (user title or auto-generated)
  public var displayTitle: String {
    if let title, !title.isEmpty {
      return title
    }
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    return formatter.string(from: createdAt)
  }

  // MARK: - Initialization

  public init(title: String? = nil) {
    self.id = UUID()
    self.title = title
    self.createdAt = Date()
    self.updatedAt = Date()
    self.duration = 0
    self.entries = []
  }

  // MARK: - Update Helpers

  /// Updates the session duration
  func updateDuration(_ newDuration: TimeInterval) {
    duration = newDuration
    updatedAt = Date()
  }
}

// MARK: - Transcription Entry

/// Represents a single transcription segment within a session.
/// Contains the transcribed text and optional word-level timing information.
@Model
@CloudSynced(recordType: "VerseTranscriptionEntry", zoneDomain: "verse-library")
public final class TranscriptionEntry: TypedIdentifiable {

  public typealias TypedIdentifierRawValue = UUID

  public var typedID: TypedIdentifier<TranscriptionEntry> {
    .init(id)
  }

  // MARK: - Core Properties

  @Attribute(.unique)
  @CloudRecordName
  public internal(set) var id: UUID

  /// The transcribed plain text
  @CloudField("text")
  public internal(set) var text: String

  /// Timestamp when this entry was captured
  @CloudField("timestamp")
  public internal(set) var timestamp: Date

  /// Word timing data stored as JSON (for playback synchronization)
  @CloudField("wordTimingsData")
  public internal(set) var wordTimingsData: Data?

  // MARK: - Relationships

  /// The parent session
  @CloudRelationship(
    "sessionID",
    target: TranscriptionSession.self,
    local: \TranscriptionEntry.session,
    requirement: .optional
  )
  var sessionRecordName: String? = nil

  @Relationship
  public internal(set) var session: TranscriptionSession? = nil

  // MARK: - Computed Properties

  /// Decoded word timings from stored JSON
  public var wordTimings: [Subtitle.WordTiming] {
    get {
      guard let data = wordTimingsData else { return [] }
      return (try? JSONDecoder().decode([Subtitle.WordTiming].self, from: data)) ?? []
    }
    set {
      wordTimingsData = try? JSONEncoder().encode(newValue)
    }
  }

  /// Formatted timestamp for display
  public var formattedTime: String {
    let formatter = DateFormatter()
    formatter.timeStyle = .medium
    return formatter.string(from: timestamp)
  }

  // MARK: - Initialization

  public init(text: String, timestamp: Date = Date(), wordTimings: [Subtitle.WordTiming] = []) {
    self.id = UUID()
    self.text = text
    self.timestamp = timestamp
    self.wordTimingsData = try? JSONEncoder().encode(wordTimings)
  }
}
