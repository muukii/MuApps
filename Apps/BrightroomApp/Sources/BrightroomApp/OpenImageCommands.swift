import Foundation
import SwiftUI

/// File > Open Image… (Command-O), after New Window, which keeps Command-N:
/// opens an image in the key window, as the window's own Open Image… button
/// does. Without a window it is disabled.
struct OpenImageCommands: Commands {

  @FocusedValue(\.openImage) private var openImage

  var body: some Commands {
    CommandGroup(after: .newItem) {
      Button {
        openImage?()
      } label: {
        Text("Open Image…", comment: "Opens the file picker to choose a photo to edit: the File menu item and the button of a window that shows no photo.")
      }
      .keyboardShortcut("o")
      .disabled(openImage == nil)
    }
  }
}

/// Opens an image in the window that publishes it. `OpenImageCommands`
/// reaches the key window's action through `FocusedValues.openImage`.
///
/// Actions of one window are equal, so the window's updates leave the menu
/// bar alone, and another window's action is not equal, so the menu item
/// follows the key window.
struct OpenImageAction: Equatable {

  private let windowID: UUID
  private let open: @MainActor () -> Void

  /// `windowID` stays the same for the life of the window that calls this.
  init(windowID: UUID, open: @escaping @MainActor () -> Void) {
    self.windowID = windowID
    self.open = open
  }

  func callAsFunction() {
    open()
  }

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.windowID == rhs.windowID
  }
}

extension FocusedValues {

  /// The key window's Open Image action; nil without a window.
  @Entry var openImage: OpenImageAction?
}
