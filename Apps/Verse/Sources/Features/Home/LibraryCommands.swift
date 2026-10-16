//
//  LibraryCommands.swift
//  Verse
//

import SwiftUI

// MARK: - LibraryCommandTarget

/// Ways to add media that Home publishes to its scene, so the File menu and
/// its shortcuts reach them from anywhere in the window.
///
/// Equality ignores the closures, which only reach Home's stable `@State`
/// storage, so re-rendering Home does not re-publish the focused value and
/// rebuild the menu (see `PlayerCommandTarget`).
struct LibraryCommandTarget: Equatable {
  let isImportingMedia: Bool
  let openYouTubeURL: () -> Void
  let importMedia: () -> Void
  let browseYouTube: () -> Void

  static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.isImportingMedia == rhs.isImportingMedia
  }
}

extension FocusedValues {
  @Entry var libraryCommandTarget: LibraryCommandTarget?
}

// MARK: - LibraryCommands

/// File menu items for adding media, following QuickTime's conventions
/// (Open… is Command-O, Open Location… is Command-L).
struct LibraryCommands: Commands {
  @FocusedValue(\.libraryCommandTarget) private var target

  var body: some Commands {
    CommandGroup(after: .newItem) {
      Button("Import Audio or Video…") {
        target?.importMedia()
      }
      .keyboardShortcut("o", modifiers: .command)
      .disabled(target == nil || target?.isImportingMedia == true)

      Button("Open YouTube URL…") {
        target?.openYouTubeURL()
      }
      .keyboardShortcut("l", modifiers: .command)
      .disabled(target == nil)

      Button("Browse YouTube") {
        target?.browseYouTube()
      }
      .disabled(target == nil)
    }
  }
}
