import CloudKitData

enum VerseDataSchema {

  static func make() throws -> CloudDataSchema {
    try CloudDataSchema(models: [
      VideoItem.self, TranscriptDocument.self, PlaybackProgress.self,
      Playlist.self, PlaylistEntry.self, SubtitleBookmark.self,
      TranscriptionSession.self, TranscriptionEntry.self, DownloadStateEntity.self,
    ])
  }

}
