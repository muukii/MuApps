//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomEngine
import BrightroomUI
import SwiftUI

/// The editor's keyboard shortcuts that no visible control holds:
/// Command-plus (or Command-equals) and Command-minus zoom in and out,
/// Command-0 zooms to fit, Command-R and Option-Command-R rotate
/// counterclockwise and clockwise, Control-Command-I shows or hides the
/// adjustments, also after the inspector was collapsed by dragging, Return
/// and Escape leave crop mode, and Escape ends the gray point while it is on.
///
/// Each shortcut sits on exactly one hidden button, because two buttons with
/// one shortcut match either of them unpredictably. The shortcuts work while
/// the toolbar's items overflow, and while the editor's window is key they
/// take precedence over the menu bar's equivalents: the window takes a key
/// before the menu bar does. So with `PhotoEditorCommands` and
/// `InspectorCommands` in the menu bar, whose items show the same keys, a key
/// runs here and its menu item's action does not run too.
///
/// In crop mode the zoom shortcuts are off, as a pinch zooms the image under
/// the crop guide there, and Control-Command-I shows the adjustments.
struct PhotoEditorKeyCommands: View {

  private let model: PhotoEditorModel
  @Binding private var document: ImageEditorDocument
  private let isLoaded: Bool

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// The zoom and rotation shortcuts work once `isLoaded`; until then the
  /// menu bar's equivalents receive them.
  init(model: PhotoEditorModel, document: Binding<ImageEditorDocument>, isLoaded: Bool) {
    self.model = model
    self._document = document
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
      .disabled(isLoaded == false || model.isCropping)

      Group {
        Button {
          model.rotate(.counterclockwise, in: $document)
        } label: {
          Text("Rotate Counterclockwise", bundle: #bundle, comment: "The Image menu item that turns the photo a quarter counterclockwise.")
        }
        .keyboardShortcut("r", modifiers: .command)

        Button {
          model.rotate(.clockwise, in: $document)
        } label: {
          Text("Rotate Clockwise", bundle: #bundle, comment: "The Image menu item that turns the photo a quarter clockwise.")
        }
        .keyboardShortcut("r", modifiers: [.option, .command])
      }
      .disabled(isLoaded == false)

      Button {
        toggleAdjustments()
      } label: {
        Text("Adjust", bundle: #bundle, comment: "The toolbar's tool that shows the adjustments in the inspector.")
      }
      .keyboardShortcut("i", modifiers: [.control, .command])

      // Disabled while they have nothing to do, so Return and Escape reach
      // the window then. Escape's one button serves crop mode and the gray
      // point, which does not run in crop mode.
      Button {
        leaveCrop()
      } label: {
        Text("Crop", bundle: #bundle, comment: "Crop mode, where the photo's crop is edited: the toolbar's tool and the Image menu item that enter and leave it, and the hidden buttons that Return and Escape press to leave it.")
      }
      .keyboardShortcut(.defaultAction)
      .disabled(model.isCropping == false)

      Button {
        escape()
      } label: {
        Text("Cancel", bundle: #bundle, comment: "Leaves crop mode, or ends the gray point without a white balance. The button is hidden; Escape presses it.")
      }
      .keyboardShortcut(.cancelAction)
      .disabled(model.isCropping == false && model.grayPointSampling == .off)
    }
    .frame(width: 0, height: 0)
    .opacity(0)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  /// Hides the adjustments while they show, and shows them otherwise, as the
  /// toolbar's Adjust toggle does; in crop mode that leaves crop mode.
  private func toggleAdjustments() {
    withAnimation(reduceMotion ? nil : .default) {
      switch model.selectedTool {
      case .adjust:
        model.select(nil, in: $document)
      case .crop, nil:
        model.select(.adjust, in: $document)
      }
    }
  }

  private func leaveCrop() {
    withAnimation(reduceMotion ? nil : .default) {
      model.leaveCrop()
    }
  }

  /// Escape: leaves crop mode, or ends the gray point, which does not run in
  /// crop mode.
  private func escape() {
    switch model.selectedTool {
    case .crop:
      leaveCrop()
    case .adjust, nil:
      model.cancelGrayPointSampling()
    }
  }
}
