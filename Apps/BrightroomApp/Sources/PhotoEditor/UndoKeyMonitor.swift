//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AppKit
import SwiftUI

/// Calls `onUndoKey` when Command-Z or Shift-Command-Z, the keys of the menu
/// bar's Undo and Redo, goes down in the view's window, and passes the key on,
/// so the menu bar's item runs after it. The editor writes a crop operation in
/// progress there, before the window's undo or redo.
///
/// An AppKit local event monitor watches the window's key-downs, as
/// `KeyPressMonitor` does, so the keys are seen whatever has focus. While
/// enabled, it calls `onUndoKey` for either key, with Caps Lock or not and
/// repeats included, when the window is key and no text is being edited (the
/// first responder is not an `NSText`): text being edited takes the keys for
/// its own undo. It never consumes a key.
struct UndoKeyMonitor: NSViewRepresentable {

  let isEnabled: Bool
  let onUndoKey: () -> Void

  func makeNSView(context: Context) -> EventView {
    let view = EventView()
    updateNSView(view, context: context)
    return view
  }

  func updateNSView(_ view: EventView, context: Context) {
    view.isEnabled = isEnabled
    view.onUndoKey = onUndoKey
  }

  /// Watches its window's key-downs while it is in a window. It takes no
  /// clicks.
  final class EventView: NSView {

    /// Undo's modifiers, then Redo's.
    private static let undoKeyModifiers: [NSEvent.ModifierFlags] = [[.command], [.command, .shift]]

    var isEnabled = false
    var onUndoKey: (() -> Void)?

    private var monitor: Any?

    isolated deinit {
      stopWatching()
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      stopWatching()
      guard window != nil else {
        return
      }

      monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
        // Local monitors run on the main thread. `NSEvent` is not Sendable,
        // so the event stays inside the main-actor closure.
        MainActor.assumeIsolated {
          _ = self?.handle(event)
        }
        return event
      }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      nil
    }

    /// Calls `onUndoKey` when `event` is a key-down of Command-Z or
    /// Shift-Command-Z in the key window while no text is being edited, and
    /// returns whether it did. The event passes on either way.
    @discardableResult
    func handle(_ event: NSEvent) -> Bool {
      guard
        isEnabled,
        event.type == .keyDown,
        let window,
        event.window === window,
        window.isKeyWindow,
        window.firstResponder is NSText == false,
        // Shift is not ignored: Shift-Command-Z reads "Z".
        event.charactersIgnoringModifiers?.lowercased() == "z",
        Self.undoKeyModifiers.contains(
          event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting([.capsLock, .numericPad, .function])
        )
      else {
        return false
      }
      onUndoKey?()
      return true
    }

    private func stopWatching() {
      if let monitor {
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
      }
    }
  }
}
