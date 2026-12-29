import VerseLibrary
//
//  PlayerCommands.swift
//  Verse
//

import SwiftUI

// MARK: - PlayerCommandTarget

/// The player actions a visible `PlayerView` publishes to its scene, so the
/// menu bar and hardware-keyboard shortcuts drive the player the user is
/// looking at.
///
/// `PlayerView` builds a new target on every body evaluation. Equality ignores
/// the closures, which only reach the view's stable `@State` storage, so an
/// unchanged target does not re-publish the focused value. Re-publishing on
/// every pass rebuilt the menu, which re-rendered the view, and on iPadOS 26.5
/// that cycle never settled.
struct PlayerCommandTarget: Equatable {
  let model: PlayerModel
  let hasSubtitles: Bool
  let isPlayerCollapsed: Bool
  let areSubtitlesHidden: Bool
  let showSubtitleSearch: () -> Void
  let showBookmarks: () -> Void
  let toggleCurrentSubtitleBookmark: () -> Void
  let followCurrentSubtitle: () -> Void
  let togglePlayerCollapsed: () -> Void
  let toggleSubtitles: () -> Void

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.model === rhs.model
      && lhs.hasSubtitles == rhs.hasSubtitles
      && lhs.isPlayerCollapsed == rhs.isPlayerCollapsed
      && lhs.areSubtitlesHidden == rhs.areSubtitlesHidden
  }
}

extension FocusedValues {
  @Entry var playerCommandTarget: PlayerCommandTarget?
}

// MARK: - PlayerCommands

/// Playback and Subtitles menus. On iPad they appear in the menu bar and the
/// Command-key shortcut overlay; on Mac, in the menu bar.
struct PlayerCommands: Commands {
  @FocusedValue(\.playerCommandTarget) private var target

  @AppStorage private var backwardSeekMode: BackwardSeekMode
  @AppStorage private var forwardSeekMode: ForwardSeekMode
  @AppStorage private var isStepModeEnabled: Bool

  init(defaults: UserDefaults?) {
    _backwardSeekMode = AppStorage(
      wrappedValue: PlaybackPreferences.innerBackwardSeekMode,
      PlaybackPreferences.innerBackwardSeekModeKey, store: defaults
    )
    _forwardSeekMode = AppStorage(
      wrappedValue: PlaybackPreferences.innerForwardSeekMode,
      PlaybackPreferences.innerForwardSeekModeKey, store: defaults
    )
    _isStepModeEnabled = AppStorage(
      wrappedValue: false, PlaybackPreferences.stepModeKey, store: defaults
    )
  }

  var body: some Commands {
    CommandMenu("Playback") {
      Button("Play/Pause") {
        target?.model.togglePlayPause()
      }
      .keyboardShortcut(.space, modifiers: [])
      .disabled(target == nil)

      Toggle("Step Mode", isOn: $isStepModeEnabled)
        .keyboardShortcut(.space, modifiers: .option)
        .disabled(target == nil)

      Divider()

      Button("Skip Back") {
        target?.model.backward(how: backwardSeekMode)
      }
      .keyboardShortcut(.leftArrow, modifiers: [])
      .disabled(target == nil)

      Button("Skip Forward") {
        target?.model.forward(how: forwardSeekMode)
      }
      .keyboardShortcut(.rightArrow, modifiers: [])
      .disabled(target == nil)

      Button("Replay Subtitle") {
        target?.model.seekToPreviousSubtitle()
      }
      .keyboardShortcut("r", modifiers: .command)
      .disabled(target?.hasSubtitles != true)

      Button("Previous Subtitle") {
        target?.model.seekToPreviousSubtitleSkip()
      }
      .keyboardShortcut(.leftArrow, modifiers: .command)
      .disabled(target?.hasSubtitles != true)

      Button("Next Subtitle") {
        target?.model.seekToNextSubtitle()
      }
      .keyboardShortcut(.rightArrow, modifiers: .command)
      .disabled(target?.hasSubtitles != true)

      Divider()

      Button("Increase Speed") {
        target?.model.increasePlaybackRate()
      }
      .keyboardShortcut(".", modifiers: .shift)
      .disabled(target == nil)

      Button("Decrease Speed") {
        target?.model.decreasePlaybackRate()
      }
      .keyboardShortcut(",", modifiers: .shift)
      .disabled(target == nil)

      Toggle("Loop", isOn: loopBinding)
        .keyboardShortcut("l", modifiers: [.command, .option])
        .disabled(target == nil)

      Divider()

      Button(target?.isPlayerCollapsed == true ? "Show Player" : "Hide Player") {
        target?.togglePlayerCollapsed()
      }
      .keyboardShortcut("p", modifiers: [.command, .option])
      .disabled(target == nil)
    }

    CommandMenu("Subtitles") {
      Button(target?.areSubtitlesHidden == true ? "Show Subtitles" : "Hide Subtitles") {
        target?.toggleSubtitles()
      }
      .disabled(target == nil)

      Button("Find in Subtitles…") {
        target?.showSubtitleSearch()
      }
      .keyboardShortcut("f", modifiers: .command)
      .disabled(target?.hasSubtitles != true)

      Button("Follow Current Subtitle") {
        target?.followCurrentSubtitle()
      }
      .keyboardShortcut("j", modifiers: .command)
      .disabled(target?.hasSubtitles != true)

      Divider()

      Button("Bookmark Current Subtitle") {
        target?.toggleCurrentSubtitleBookmark()
      }
      .keyboardShortcut("d", modifiers: .command)
      .disabled(target?.hasSubtitles != true)

      Button("Show Bookmarks") {
        target?.showBookmarks()
      }
      .keyboardShortcut("b", modifiers: [.command, .option])
      .disabled(target == nil)
    }
  }

  private var loopBinding: Binding<Bool> {
    Binding(
      get: { target?.model.isLoopingEnabled ?? false },
      set: { target?.model.isLoopingEnabled = $0 }
    )
  }
}
