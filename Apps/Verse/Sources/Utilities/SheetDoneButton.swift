//
//  SheetDoneButton.swift
//  Verse
//

import SwiftUI

extension View {
  /// Adds a Done button to a sheet that iOS closes by swiping down.
  ///
  /// Mac sheets have no swipe-to-dismiss and Escape alone does not close them,
  /// so without this the sheet could only be left by choosing a result. Escape
  /// triggers the button as well. iOS is unchanged.
  func sheetDoneButton() -> some View {
    modifier(SheetDoneButtonModifier())
  }
}

private struct SheetDoneButtonModifier: ViewModifier {
  @Environment(\.dismiss) private var dismiss

  func body(content: Content) -> some View {
    #if os(macOS)
    content
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") {
            dismiss()
          }
          .keyboardShortcut(.cancelAction)
        }
      }
    #else
    content
    #endif
  }
}
