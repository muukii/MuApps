//
//  DownloadStateEntity.swift
//  YouTubeSubtitle
//
//  Created by Hiroshi Kimura on 2025/12/06.
//

import Foundation
import SwiftData
import TypedIdentifier

/// Represents an active download state.
/// This entity exists only during download (pending or downloading).
/// When download completes, fails, or is cancelled, this entity is deleted.
@Model
public final class DownloadStateEntity: TypedIdentifiable {

  public typealias TypedIdentifierRawValue = UUID

  public var typedID: TypedIdentifier<DownloadStateEntity> {
    .init(id)
  }

  public var id: UUID

  /// Stream URL for downloading
  public var streamURL: String

  /// Separate AAC audio for adaptive video. Nil preserves legacy progressive jobs.
  public var audioStreamURL: String? = nil

  /// File extension (mp4, webm, etc.)
  public var fileExtension: String

  /// Status: "pending" or "downloading"
  public var statusRawValue: String

  /// Inverse relationship to VideoItem
  public var videoItem: VideoItem?

  // MARK: - Status Enum

  public enum Status: String {
    case pending
    case downloading
  }

  public var status: Status {
    get { Status(rawValue: statusRawValue) ?? .pending }
    set { statusRawValue = newValue.rawValue }
  }

  // MARK: - Initialization

  public init(streamURL: String, fileExtension: String, audioStreamURL: String? = nil) {
    self.id = UUID()
    self.streamURL = streamURL
    self.audioStreamURL = audioStreamURL
    self.fileExtension = fileExtension
    self.statusRawValue = Status.pending.rawValue
  }
}
