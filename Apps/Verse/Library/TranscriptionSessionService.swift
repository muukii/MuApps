import CloudKitDataStack
import Foundation
import Observation
import SwiftData

//
//  TranscriptionSessionService.swift
//  YouTubeSubtitle
//
//  Created by Claude on 2025/12/14.
//

/// Service for managing transcription sessions with CRUD operations.
@Observable
@MainActor
public final class TranscriptionSessionService {

  private let store: CloudDataStore
  private var modelContext: ModelContext { store.modelContainer.mainContext }

  init(store: CloudDataStore) {
    self.store = store
  }

  // MARK: - Create

  /// Create a new transcription session.
  @discardableResult
  public func createSession(title: String? = nil) throws -> TranscriptionSession {
    try store.transaction { transaction in
      let session = TranscriptionSession(title: title)
      try transaction.insert(session)
      return session
    }
  }

  /// Add an entry to an existing session.
  @discardableResult
  public func addEntry(
    to session: TranscriptionSession,
    text: String,
    timestamp: Date = Date(),
    wordTimings: [Subtitle.WordTiming] = []
  ) throws -> TranscriptionEntry {
    try store.transaction { transaction in
      let entry = TranscriptionEntry(text: text, timestamp: timestamp, wordTimings: wordTimings)
      entry.session = session
      entry.sessionRecordName = session.id.uuidString
      session.updatedAt = Date()
      try transaction.insert(entry)
      try transaction.synchronize(session)
      return entry
    }
  }

  // MARK: - Read

  /// Fetch all sessions sorted by creation date (newest first).
  public func fetchAll() throws -> [TranscriptionSession] {
    let descriptor = FetchDescriptor<TranscriptionSession>(
      sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
    )
    return try modelContext.fetch(descriptor)
  }

  /// Fetch sessions with pagination.
  public func fetchAll(limit: Int, offset: Int = 0) throws -> [TranscriptionSession] {
    var descriptor = FetchDescriptor<TranscriptionSession>(
      sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
    )
    descriptor.fetchLimit = limit
    descriptor.fetchOffset = offset
    return try modelContext.fetch(descriptor)
  }

  /// Fetch a single session by ID.
  public func fetchSession(byID id: UUID) throws -> TranscriptionSession? {
    let descriptor = FetchDescriptor<TranscriptionSession>(
      predicate: #Predicate { $0.id == id }
    )
    return try modelContext.fetch(descriptor).first
  }

  /// Search sessions by title or content.
  public func search(query: String) throws -> [TranscriptionSession] {
    guard !query.isEmpty else { return try fetchAll() }

    let lowercaseQuery = query.lowercased()

    // Fetch all sessions and filter in memory
    // (SwiftData doesn't support complex nested predicates well)
    let allSessions = try fetchAll()
    return allSessions.filter { session in
      // Match title
      if let title = session.title?.lowercased(), title.contains(lowercaseQuery) {
        return true
      }
      // Match entry text
      return session.entries.contains { entry in
        entry.text.lowercased().contains(lowercaseQuery)
      }
    }
  }

  /// Get total count of sessions.
  public func count() throws -> Int {
    let descriptor = FetchDescriptor<TranscriptionSession>()
    return try modelContext.fetchCount(descriptor)
  }

  // MARK: - Update

  /// Update a session's title.
  public func updateTitle(_ session: TranscriptionSession, title: String?) throws {
    try store.transaction { transaction in
      session.title = title
      session.updatedAt = Date()
      try transaction.synchronize(session)
    }
  }

  /// Update a session's duration.
  public func updateDuration(_ session: TranscriptionSession, duration: TimeInterval) throws {
    try store.transaction { transaction in
      session.updateDuration(duration)
      try transaction.synchronize(session)
    }
  }

  /// Finalize a session (set final duration and save).
  public func finalizeSession(_ session: TranscriptionSession, duration: TimeInterval) throws {
    try updateDuration(session, duration: duration)
  }

  // MARK: - Delete

  /// Deletes the session and enqueues deletion for every entry.
  public func deleteSession(_ session: TranscriptionSession) throws {
    try deleteSessions([session])
  }

  /// Delete multiple sessions.
  public func deleteSessions(_ sessions: [TranscriptionSession]) throws {
    try store.transaction { transaction in
      for session in sessions {
        let name = session.id.uuidString
        for entry in try modelContext.fetch(
          FetchDescriptor<TranscriptionEntry>(
            predicate: #Predicate { $0.sessionRecordName == name }
          )
        ) { try transaction.deleteFromLibrary(entry) }
        try transaction.deleteFromLibrary(session)
      }
    }
  }

  /// Delete all sessions.
  public func deleteAll() throws {
    try deleteSessions(fetchAll())
  }

  /// Delete a single entry from a session.
  public func deleteEntry(_ entry: TranscriptionEntry) throws {
    try store.transaction { transaction in
      if let session = entry.session {
        session.updatedAt = Date()
        try transaction.synchronize(session)
      }
      try transaction.deleteFromLibrary(entry)
    }
  }

  // MARK: - Statistics

  /// Get statistics about transcription sessions.
  public func statistics() throws -> SessionStatistics {
    let sessions = try fetchAll()
    let totalDuration = sessions.reduce(0) { $0 + $1.duration }
    let totalEntries = sessions.reduce(0) { $0 + $1.entries.count }

    return SessionStatistics(
      sessionCount: sessions.count,
      totalDuration: totalDuration,
      totalEntries: totalEntries
    )
  }
}

// MARK: - Statistics

extension TranscriptionSessionService {
  public struct SessionStatistics: Sendable {
    public let sessionCount: Int
    public let totalDuration: TimeInterval
    public let totalEntries: Int

    public var formattedDuration: String {
      let hours = Int(totalDuration) / 3600
      let minutes = (Int(totalDuration) % 3600) / 60
      let seconds = Int(totalDuration) % 60

      if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, seconds)
      } else {
        return String(format: "%d:%02d", minutes, seconds)
      }
    }
  }
}
