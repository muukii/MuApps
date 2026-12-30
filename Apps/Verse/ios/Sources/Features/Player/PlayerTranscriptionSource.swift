import VerseLibrary

/// The file, document and visible cues that a transcription started from.
/// Their lifetimes differ: CloudKit may install either asset first.
@MainActor
struct PlayerTranscriptionSource {
  let playback: VerseContentStore.PlaybackIdentity
  let revision: String?
  let subtitles: Subtitle?

  var hasWordTimings: Bool {
    subtitles?.cues.contains(where: \.hasWordTimings) == true
  }

  var isWaitingForDocument: Bool {
    revision != nil && subtitles == nil
  }

  var needsAutomaticTranscription: Bool {
    !isWaitingForDocument && subtitles?.manuallyEditedAt == nil && !hasWordTimings
  }

  func canSave(
    for item: VideoItem,
    in content: VerseContentStore,
    visibleSubtitles: Subtitle?
  ) -> Bool {
    guard playback == content.playbackIdentity(for: item),
      revision == item.transcript?.revision
    else { return false }

    let snapshot = Subtitle.RevisionSnapshot(subtitles)
    return snapshot.matches(visibleSubtitles) && snapshot.matches(item.cachedSubtitles)
  }
}
