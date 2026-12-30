import Testing

@testable import Verse

@Suite("URL input pasteboard autofill")
@MainActor
struct URLInputSheetTests {

  private let url = "https://youtu.be/dQw4w9WgXcQ?si=share&t=42"

  @Test
  func fillsAnEmptyUnfocusedField() {
    var input = URLInputSheet.Input()

    #expect(input.shouldReadPasteboard(changeCount: 1, isFocused: false))
    input.autofill(" \n\(url)\n", changeCount: 1, isFocused: false)

    #expect(input.text == url)
  }

  @Test
  func preservesExistingText() {
    var input = URLInputSheet.Input()
    input.text = "https://youtube.com/watch?v=abcdefghijk"

    #expect(!input.shouldReadPasteboard(changeCount: 1, isFocused: false))
    input.autofill(url, changeCount: 1, isFocused: false)

    #expect(input.text == "https://youtube.com/watch?v=abcdefghijk")
  }

  @Test
  func doesNotReadWhileTyping() {
    var input = URLInputSheet.Input()

    #expect(!input.shouldReadPasteboard(changeCount: 1, isFocused: true))
    #expect(input.shouldReadPasteboard(changeCount: 1, isFocused: false))
    input.autofill(url, changeCount: 1, isFocused: true)

    #expect(input.text.isEmpty)
  }

  @Test
  func preservesEditsMadeDuringDetection() {
    var input = URLInputSheet.Input()
    #expect(input.shouldReadPasteboard(changeCount: 1, isFocused: false))
    input.text = "typing"

    input.autofill(url, changeCount: 1, isFocused: false)

    #expect(input.text == "typing")
  }

  @Test
  func clearingDoesNotReinsertTheSamePasteboardChange() {
    var input = URLInputSheet.Input()
    #expect(input.shouldReadPasteboard(changeCount: 1, isFocused: false))
    input.autofill(url, changeCount: 1, isFocused: false)
    input.text = ""

    #expect(!input.shouldReadPasteboard(changeCount: 1, isFocused: false))
    #expect(input.shouldReadPasteboard(changeCount: 2, isFocused: false))
    input.autofill(url, changeCount: 2, isFocused: false)

    #expect(input.text == url)
  }

  @Test
  func ignoresInvalidContentAndAcceptsTheNextCopy() {
    var input = URLInputSheet.Input()
    #expect(input.shouldReadPasteboard(changeCount: 1, isFocused: false))
    input.autofill("https://example.com/dQw4w9WgXcQ", changeCount: 1, isFocused: false)
    #expect(input.text.isEmpty)
    #expect(!input.shouldReadPasteboard(changeCount: 1, isFocused: false))

    #expect(input.shouldReadPasteboard(changeCount: 2, isFocused: false))
    input.autofill(url, changeCount: 2, isFocused: false)

    #expect(input.text == url)
  }

  @Test
  func ignoresDuplicateCompletionAfterClearing() {
    var input = URLInputSheet.Input()
    input.autofill(url, changeCount: 1, isFocused: false)
    input.text = ""

    input.autofill(url, changeCount: 1, isFocused: false)

    #expect(input.text.isEmpty)
  }

  @Test
  func pendingDetectionDoesNotConsumeThePasteboardChange() {
    var input = URLInputSheet.Input()
    #expect(input.shouldReadPasteboard(changeCount: 1, isFocused: false))

    // A cancelled classification never reaches autofill.
    #expect(input.shouldReadPasteboard(changeCount: 1, isFocused: false))

    input.autofill(url, changeCount: 1, isFocused: false)
    #expect(input.text == url)
  }

  @Test
  func missingOrDeniedContentIsNotRetriedUntilTheNextCopy() {
    var input = URLInputSheet.Input()

    input.autofill(nil, changeCount: 1, isFocused: false)

    #expect(input.text.isEmpty)
    #expect(!input.shouldReadPasteboard(changeCount: 1, isFocused: false))
    #expect(input.shouldReadPasteboard(changeCount: 2, isFocused: false))
  }

}
