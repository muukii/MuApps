//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import SwiftUI

/// The editor's keyboard shortcuts that no visible control holds:
/// Command-plus (or Command-equals) and Command-minus zoom in and out,
/// Command-0 zooms to fit, Control-Command-I shows or hides the adjustments,
/// also after the inspector was collapsed by dragging, and Escape ends the
/// gray point while it is on.
///
/// Each shortcut sits on exactly one hidden button, because two buttons with
/// one shortcut match either of them unpredictably. The shortcuts work while
/// the toolbar's items overflow, and while the editor's window is key they
/// take precedence over the menu bar's equivalents: the window takes a key
/// before the menu bar does. So with `PhotoEditorCommands` and
/// `InspectorCommands` in the menu bar, whose items show the same keys, a key
/// runs here and its menu item's action does not run too.
struct PhotoEditorKeyCommands: View {

  private let model: PhotoEditorModel
  private let isLoaded: Bool

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// The zoom shortcuts work once `isLoaded`; until then the menu bar's
  /// equivalents receive them.
  init(model: PhotoEditorModel, isLoaded: Bool) {
    self.model = model
    self.isLoaded = isLoaded
  }

  var body: some View {
    // The buttons are never seen or read; their titles only name them.
    ZStack {
      Group {
        // Command-equals is Command-plus without Shift, which does not match
        // "+".
        Button {
          model.zoomIn()
        } label: {
          Text("Zoom In", bundle: #bundle, comment: "Zooms in on the photo: the toolbar button and the View menu item.")
        }
        .keyboardShortcut("=", modifiers: .command)

        Button {
          model.zoomIn()
        } label: {
          Text("Zoom In", bundle: #bundle, comment: "Zooms in on the photo: the toolbar button and the View menu item.")
        }
        .keyboardShortcut("+", modifiers: .command)

        Button {
          model.zoomOut()
        } label: {
          Text("Zoom Out", bundle: #bundle, comment: "Zooms out of the photo: the toolbar button and the View menu item.")
        }
        .keyboardShortcut("-", modifiers: .command)

        Button {
          model.zoomToFit()
        } label: {
          Text("Zoom to Fit", bundle: #bundle, comment: "The View menu item that zooms the photo to fit the window.")
        }
        .keyboardShortcut("0", modifiers: .command)
      }
      .disabled(isLoaded == false)

      Button {
        toggleAdjustments()
      } label: {
        Text("Adjust", bundle: #bundle, comment: "The toolbar's tool that shows the adjustments in the inspector.")
      }
      .keyboardShortcut("i", modifiers: [.control, .command])

      // Present only while sampling, so Escape reaches the window otherwise.
      if model.grayPointSampling != .off {
        Button {
          model.cancelGrayPointSampling()
        } label: {
          Text("Cancel", bundle: #bundle, comment: "Ends the gray point without a white balance. The button is hidden; Escape presses it.")
        }
        .keyboardShortcut(.cancelAction)
      }
    }
    .frame(width: 0, height: 0)
    .opacity(0)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  /// Hides the adjustments while they show, and shows them otherwise, as the
  /// toolbar's Adjust toggle does.
  private func toggleAdjustments() {
    withAnimation(reduceMotion ? nil : .default) {
      switch model.selectedTool {
      case .adjust:
        model.select(nil)
      case nil:
        model.select(.adjust)
      }
    }
  }
}
