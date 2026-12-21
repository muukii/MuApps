import AppKit
import Testing

@testable import PhotoEditor

/// The undo-key monitor's view in a window that reports key without being
/// ordered on screen: which built key events call it. The monitor passes
/// every key on, so the menu bar's Undo and Redo run after it. Nothing is
/// posted to the system.
@MainActor
@Suite(.serialized)
struct UndoKeyMonitorTests {

  /// A monitor in a key window, counting the keys it reports.
  @MainActor
  final class Fixture {

    var undoKeys = 0

    let window = HoldKeyMonitorTests.Fixture.makeWindow()
    let view = UndoKeyMonitor.EventView(frame: CGRect(x: 0, y: 0, width: 300, height: 100))

    init() {
      view.isEnabled = true
      view.onUndoKey = { [weak self] in
        self?.undoKeys += 1
      }
      window.contentView?.addSubview(view)
    }

    /// A Z key event in `window`, or in the fixture's window: Undo's with
    /// Command, Redo's with Shift-Command.
    func key(
      _ characters: String = "z",
      type: NSEvent.EventType = .keyDown,
      modifiers: NSEvent.ModifierFlags = .command,
      isRepeat: Bool = false,
      in window: NSWindow? = nil
    ) throws -> NSEvent {
      try #require(
        NSEvent.keyEvent(
          with: type,
          location: .zero,
          modifierFlags: modifiers,
          timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: (window ?? self.window).windowNumber,
          context: nil,
          characters: characters,
          charactersIgnoringModifiers: characters,
          isARepeat: isRepeat,
          // kVK_ANSI_Z
          keyCode: 6
        )
      )
    }

    func close() {
      view.removeFromSuperview()
      window.close()
    }
  }

  @Test func `Command-Z and Shift-Command-Z call it, repeats and Caps Lock included`() throws {
    let fixture = Fixture()
    defer { fixture.close() }

    #expect(fixture.view.handle(try fixture.key()))
    #expect(fixture.view.handle(try fixture.key("Z", modifiers: [.command, .shift])))
    #expect(fixture.view.handle(try fixture.key(isRepeat: true)))
    #expect(fixture.view.handle(try fixture.key("Z", modifiers: [.command, .capsLock])))
    #expect(fixture.undoKeys == 4)
  }

  @Test func `Other keys and modifiers, and key-ups, do not call it`() throws {
    let fixture = Fixture()
    defer { fixture.close() }

    #expect(fixture.view.handle(try fixture.key(modifiers: [])) == false)
    #expect(fixture.view.handle(try fixture.key("Ω", modifiers: [.command, .option])) == false)
    #expect(fixture.view.handle(try fixture.key(modifiers: [.command, .option])) == false)
    #expect(fixture.view.handle(try fixture.key(modifiers: [.command, .control])) == false)
    #expect(fixture.view.handle(try fixture.key("x")) == false)
    #expect(fixture.view.handle(try fixture.key(type: .keyUp)) == false)
    #expect(fixture.undoKeys == 0)
  }

  @Test func `Keys of another window, of a window that is not key, while text is edited or while disabled do not call it`() throws {
    let fixture = Fixture()
    defer { fixture.close() }
    let other = HoldKeyMonitorTests.Fixture.makeWindow()
    defer { other.close() }

    #expect(fixture.view.handle(try fixture.key(in: other)) == false)

    fixture.window.reportsKey = false
    #expect(fixture.view.handle(try fixture.key()) == false)
    fixture.window.reportsKey = true

    fixture.view.isEnabled = false
    #expect(fixture.view.handle(try fixture.key()) == false)
    fixture.view.isEnabled = true

    // The keys run the text's own undo then.
    let textView = NSTextView(frame: CGRect(x: 0, y: 0, width: 100, height: 20))
    fixture.window.contentView?.addSubview(textView)
    try #require(fixture.window.makeFirstResponder(textView))
    #expect(fixture.view.handle(try fixture.key()) == false)

    textView.removeFromSuperview()
    #expect(fixture.view.handle(try fixture.key()))
    fixture.view.removeFromSuperview()
    #expect(fixture.view.handle(try fixture.key()) == false, "Out of its window it watches nothing.")
    #expect(fixture.undoKeys == 1)
  }

  /// A test window is never the application's key window, so AppKit
  /// delivers the key no further than the monitors.
  @Test func `The monitor sees the keys through the application's dispatch`() throws {
    let fixture = Fixture()
    defer { fixture.close() }

    NSApplication.shared.sendEvent(try fixture.key())
    #expect(fixture.undoKeys == 1)
  }
}
