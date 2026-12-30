import AppUIComponents
import CaptureAudio
import CaptureBauhaus
import CaptureDoodle
import CapturePhoto
import JournalVault

extension CardEditDraft {

  /// Authored-content projection for read-only display and export styles.
  ///
  /// `CardEditDraft` remains app state owned by the creation/editing feature.
  /// `AppUIComponents` receives only this value projection, so the UI module
  /// does not depend back on the app target.
  @MainActor
  var entryContent: EntryContent {
    let body: EntryContent.Body

    switch kind {
    case .text:
      body = .text(text)
    case .todo:
      body = .todo(
        TodoContentSource(text: text, completedAt: completedAt)
      )
    case .link:
      body = .link(text)
    case .file:
      body = .file(FileContentSource(displayName: text))
    case .photo:
      body = .photo(
        PhotoContentSource(
          imageData: photo?.imageData,
          pixelSize: photo?.pixelSize
        )
      )
    case .video:
      body = .video(
        VideoContentSource(
          fileURL: video?.fileURL,
          pixelSize: video?.pixelSize
        )
      )
    case .livePhoto:
      body = .livePhoto(
        LivePhotoContentSource(
          stillImageData: livePhoto?.stillImageData,
          pairedVideoFileURL: livePhoto?.pairedVideoFileURL,
          pixelSize: livePhoto?.pixelSize
        )
      )
    case .audio:
      body = .audio(
        AudioContentSource(
          fileURL: audio?.fileURL,
          waveformLevels: audio?.waveform?.levels,
          duration: audio?.duration
        )
      )
    case .suggestion:
      body = .suggestion(
        SuggestionContentSource(
          suggestion: suggestion,
          mediaFileURLsByResourceID: suggestionMediaFileURLsByResourceID
        )
      )
    case .doodle:
      body = .doodle(DoodleContentSource(drawing: doodle))
    case .bauhaus:
      body = .bauhaus(BauhausContentSource(document: bauhaus))
    case .unknown:
      body = .unknown
    @unknown default:
      body = .unknown
    }

    return EntryContent(
      id: displayID,
      createdAt: createdAt,
      body: body
    )
  }
}
