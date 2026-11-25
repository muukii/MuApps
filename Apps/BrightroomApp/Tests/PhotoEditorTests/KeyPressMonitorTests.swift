import AppKit
import Testing

@testable import PhotoEditor

/// The key-press monitor's view in a window that reports key without being
/// ordered on screen: which built key events it consumes, when it presses,
/// and where a key goes while text is being edited. Nothing is posted to the
/// system.
@MainActor
@Suite(.serialized)
struct KeyPressMonitorTests {

  /// A monitor of C in a key window, counting presses.
  @MainActor
  final class Fixture {

    var presses = 0

    let window = HoldKeyMonitorTests.Fixture.makeWindow()
    let view = KeyPressMonitor.EventView(frame: CGRect(x: 0, y: 0, width: 300, height: 100))

    init() {
      view.key = "c"
      view.isEnabled = true
      view.onPress = { [weak self] in
        self?.presses += 1
      }
      window.contentView?.addSubview(view)
    }

    /// A key event for `characters` in `window`, or in the fixture's window.
    func key(
      _ type: NSEvent.EventType,
      _ characters: String,
      modifiers: NSEvent.ModifierFlags = [],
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
          // kVK_ANSI_C
          keyCode: 8
        )
      )
    }

    /// A text view of the window, editing text.
    func editText() throws -> NSTextView {
      let textView = NSTextView(frame: CGRect(x: 0, y: 0, width: 100, height: 20))
      window.contentView?.addSubview(textView)
      try #require(window.makeFirstResponder(textView))
      return textView
    }

    func close() {
      view.removeFromSuperview()
      window.close()
    }
  }

  @Test func `A key-down presses once, its repeats are consumed and press nothing, and the key-up passes on`() throws {
    let fixture = Fixture()
    defer { fixture.close() }

    #expect(fixture.view.consumes(try fixture.key(.keyDown, "c")))
    #expect(fixture.presses == 1)
    #expect(fixture.view.consumes(try fixture.key(.keyDown, "c", isRepeat: true)))
    #expect(fixture.presses == 1)
    #expect(fixture.view.consumes(try fixture.key(.keyUp, "c")) == false)
    #expect(fixture.view.consumes(try fixture.key(.keyDown, "c")))
    #expect(fixture.presses == 2)
  }

  @Test func `The key presses with Caps Lock on, and Command-C, Shift-C and other keys pass on`() throws {
    let fixture = Fixture()
    defer { fixture.close() }

    #expect(fixture.view.consumes(try fixture.key(.keyDown, "C", modifiers: .capsLock)))
    #expect(fixture.presses == 1)
    #expect(fixture.view.consumes(try fixture.key(.keyDown, "c", modifiers: .command)) == false)
    #expect(fixture.view.consumes(try fixture.key(.keyDown, "C", modifiers: .shift)) == false)
    #expect(fixture.view.consumes(try fixture.key(.keyDown, "x")) == false)
    #expect(fixture.presses == 1)
  }

  @Test func `While text is edited the key goes to the text, enabled or not, and presses nothing`() throws {
    let fixture = Fixture()
    defer { fixture.close() }
    let textView = try fixture.editText()

    // Consumed so the menu bar's Crop item, which shows the key, cannot take
    // it from the text.
    #expect(fixture.view.consumes(try fixture.key(.keyDown, "c")))
    #expect(textView.string == "c")
    fixture.view.isEnabled = false
    #expect(fixture.view.consumes(try fixture.key(.keyDown, "c")))
    #expect(textView.string == "cc")
    #expect(fixture.presses == 0)

    // Other keys reach the text the usual way.
    #expect(fixture.view.consumes(try fixture.key(.keyDown, "x")) == false)
  }

  @Test func `Keys of another window, or of a window that is not key, pass on`() throws {
    let fixture = Fixture()
    defer { fixture.close() }
    let other = HoldKeyMonitorTests.Fixture.makeWindow()
    defer { other.close() }

    #expect(fixture.view.consumes(try fixture.key(.keyDown, "c", in: other)) == false)

    fixture.window.reportsKey = false
    #expect(fixture.view.consumes(try fixture.key(.keyDown, "c")) == false)
    #expect(fixture.presses == 0)
  }

  @Test func `A disabled monitor passes the key on, and one out of its window consumes nothing`() throws {
    let fixture = Fixture()
    defer { fixture.close() }

    fixture.view.isEnabled = false
    #expect(fixture.view.consumes(try fixture.key(.keyDown, "c")) == false)

    fixture.view.isEnabled = true
    fixture.view.removeFromSuperview()
    #expect(fixture.view.consumes(try fixture.key(.keyDown, "c")) == false)
    #expect(fixture.presses == 0)
  }
}
