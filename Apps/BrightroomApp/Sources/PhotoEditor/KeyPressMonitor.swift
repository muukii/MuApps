//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AppKit
import SwiftUI

/// Calls `onPress` when a key is pressed in the view's window without a
/// modifier: C, which enters and leaves crop mode.
///
/// An AppKit local event monitor watches the window's key-downs, as
/// `HoldKeyMonitor` does, so the key works whatever has focus, a slider
/// included. While enabled, it consumes the key, plain or with Caps Lock,
/// when the window is key; a held key's repeats are consumed and do nothing.
/// With any other modifier the key passes on.
///
/// While text is being edited (the first responder is an `NSText`), the key
/// is the text's: the monitor hands it to the window itself and consumes it,
/// enabled or not. AppKit offers a key-down to the menu bar before the first
/// responder, so the menu bar item that shows the key (the Image menu's
/// Crop, C) would otherwise take it from the text, disabled or not.
struct KeyPressMonitor: NSViewRepresentable {

  /// The key, as a lowercase character.
  let key: String
  let isEnabled: Bool
  let onPress: () -> Void

  func makeNSView(context: Context) -> EventView {
    let view = EventView()
    updateNSView(view, context: context)
    return view
  }

  func updateNSView(_ view: EventView, context: Context) {
    view.key = key
    view.isEnabled = isEnabled
    view.onPress = onPress
  }

  /// Watches its window's key-downs while it is in a window. It takes no
  /// clicks.
  final class EventView: NSView {

    var key = ""
    var isEnabled = false
    var onPress: (() -> Void)?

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
        // so the event stays inside the main-actor closure and only the
        // decision comes out of it.
        let consumed = MainActor.assumeIsolated {
          self?.consumes(event) ?? false
        }
        if consumed {
          return nil
        }
        return event
      }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      nil
    }

    /// Whether the monitor consumes `event`: the key without a modifier, in
    /// the key window. A consumed key-down that is not a repeat calls
    /// `onPress`; while text is being edited, the key goes to the text
    /// instead.
    func consumes(_ event: NSEvent) -> Bool {
      guard
        event.type == .keyDown,
        let window,
        event.window === window,
        window.isKeyWindow,
        event.charactersIgnoringModifiers?.lowercased() == key,
        event.modifierFlags
          .intersection(.deviceIndependentFlagsMask)
          .subtracting([.capsLock, .numericPad, .function])
          .isEmpty
      else {
        return false
      }

      if window.firstResponder is NSText {
        // The window delivers the key to the text and its input method, past
        // the menu bar's key equivalents.
        window.sendEvent(event)
        return true
      }
      guard isEnabled else {
        return false
      }
      if event.isARepeat == false {
        onPress?()
      }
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
