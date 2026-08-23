import Foundation
import JournalVault
import SwiftUI
import TypedIdentifier

/// Routes one authored entry content value to its content-specific view.
///
/// The router owns no visual decisions. Each leaf view receives its own concrete
/// style, so text, links, media, audio, and authored formats can evolve without a
/// shared card-shaped presentation contract.
public struct EntryContentView: View {

  /// An interaction emitted by rendered authored content.
  public enum Action: Sendable {
    /// Requests that the owner toggles the Todo completion state.
    case toggleTodoCompletion
  }

  /// Handles interactions emitted by this content renderer.
  public typealias ActionHandler = @MainActor (Action) -> Void

  /// Controls whether rendered content exposes an interaction to its owner.
  public enum Interaction {
    /// Renders content without an interaction affordance.
    case readOnly

    /// Renders supported interaction affordances and sends their actions to the
    /// owning feature.
    ///
    /// - Parameters:
    ///   - isEnabled: Whether mutation controls currently accept input.
    ///   - onAction: Handles an action emitted by the rendered content.
    case interactive(
      isEnabled: Bool = true,
      onAction: ActionHandler
    )
  }

  let content: EntryContent
  let style: EntryContentStyle
  let interaction: Interaction

  public init(
    content: EntryContent,
    style: EntryContentStyle = .cell,
    interaction: Interaction = .readOnly
  ) {
    self.content = content
    self.style = style
    self.interaction = interaction
  }

  public var body: some View {
    ZStack {
      switch content.body {
      case .text(let text):
        TextContentView(
          text: text,
          style: style.text
        )
      case .todo(let todo):
        TodoContentView(
          source: todo,
          style: style.todo,
          interaction: todoInteraction
        )
      case .link(let urlString):
        LinkContentView(urlString: urlString, style: style.link)
      case .file(let file):
        FileContentView(file: file, style: style.file)
      case .photo(let photo):
        PhotoContentView(photo: photo, style: style.photo)
      case .video(let video):
        VideoContentView(video: video, style: style.video)
      case .livePhoto(let livePhoto):
        LivePhotoContentView(livePhoto: livePhoto, style: style.livePhoto)
      case .audio(let audio):
        AudioContentView(audio: audio, style: style.audio)
      case .suggestion(let suggestion):
        SuggestionContentView(suggestion: suggestion, style: style.suggestion)
      case .doodle(let doodle):
        DoodleContentView(doodle: doodle, style: style.doodle)
      case .bauhaus(let bauhaus):
        BauhausContentView(bauhaus: bauhaus, style: style.bauhaus)
      case .unknown:
        UnknownContentView(style: style.unknown)
      }
    }
  }

  private var todoInteraction: TodoContentView.Interaction {
    switch interaction {
    case .readOnly:
      .readOnly
    case .interactive(let isEnabled, let onAction):
      .interactive(isEnabled: isEnabled) {
        onAction(.toggleTodoCompletion)
      }
    }
  }
}

/// A complete set of content-owned styles for one placement.
///
/// This public type selects a preset only. The concrete visual values live on
/// each leaf view's `Style`, keeping unrelated content formats independent.
public enum EntryContentStyle: Hashable, Sendable {
  /// Compact preview embedded in the entry composer.
  case composer

  /// Natural-height authored content used by every Home tree placement.
  case cell

  fileprivate var text: TextContentView.Style { .init(self) }
  fileprivate var todo: TodoContentView.Style { .init(self) }
  fileprivate var link: LinkContentView.Style { .init(self) }
  fileprivate var file: FileContentView.Style { .init(self) }
  fileprivate var photo: PhotoContentView.Style { .init(self) }
  fileprivate var video: VideoContentView.Style { .init(self) }
  fileprivate var livePhoto: LivePhotoContentView.Style { .init(self) }
  fileprivate var audio: AudioContentView.Style { .init(self) }
  fileprivate var suggestion: SuggestionContentView.Style { .init(self) }
  fileprivate var doodle: DoodleContentView.Style { .init(self) }
  fileprivate var bauhaus: BauhausContentView.Style { .init(self) }
  fileprivate var unknown: UnknownContentView.Style { .init(self) }
}

/// Metadata and authored body for one persisted, draft, or export-ready entry.
///
/// The value carries the same typed identity as its `JournalVault.Card`, while
/// media remains detached authored data or file references rather than live
/// SwiftData models. Saved-entry readers and draft editors can therefore build
/// this small value at their observation boundary.
public struct EntryContent: Identifiable, Equatable, Sendable {

  /// Authored payload rendered by `EntryContentView`.
  public enum Body: Equatable, Sendable {
    /// Plain written content.
    case text(String)

    /// One actionable item and its optional completion timestamp.
    case todo(TodoContentSource)

    /// A web address stored in its canonical string form.
    case link(String)

    /// A generic file and its available local metadata.
    case file(FileContentSource)

    /// A still-image resource or in-memory draft.
    case photo(PhotoContentSource)

    /// A video resource or temporary draft file.
    case video(VideoContentSource)

    /// A paired still image and motion resource.
    case livePhoto(LivePhotoContentSource)

    /// An audio resource with optional waveform and duration metadata.
    case audio(AudioContentSource)

    /// A detached Journaling Suggestion payload and its local resources.
    case suggestion(SuggestionContentSource)

    /// A vector drawing document.
    case doodle(DoodleContentSource)

    /// A geometric grid artwork document.
    case bauhaus(BauhausContentSource)

    /// Content authored by a newer app version that this build cannot decode.
    case unknown
  }

  /// Stable identity of the logical entry represented by this value.
  public let id: JournalVault.Card.TypedID

  /// Time at which the entry was originally authored.
  public let createdAt: Date

  /// Content-specific authored payload.
  public let body: Body

  public init(
    id: JournalVault.Card.TypedID,
    createdAt: Date,
    body: Body
  ) {
    self.id = id
    self.createdAt = createdAt
    self.body = body
  }

  /// Modality derived from `body`, avoiding duplicated kind state.
  public var kind: JournalVault.Card.Kind {
    switch body {
    case .text:
      .text
    case .todo:
      .todo
    case .link:
      .link
    case .file:
      .file
    case .photo:
      .photo
    case .video:
      .video
    case .livePhoto:
      .livePhoto
    case .audio:
      .audio
    case .suggestion:
      .suggestion
    case .doodle:
      .doodle
    case .bauhaus:
      .bauhaus
    case .unknown:
      .unknown
    }
  }
}
