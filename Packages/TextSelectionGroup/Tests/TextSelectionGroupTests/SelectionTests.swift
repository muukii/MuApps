import Foundation
import Testing
@testable import TextSelectionGroup

#if os(macOS)
@Test func selectsWrappedTextAndAdjacentCards() throws {
  let document = "あいうえ\nかき\nさし"
  func row(_ start: Int, x: Int, y: Int) throws -> Row {
    try #require(
      Row(
        (0..<2).map { i in
          Glyph(index: start + i, end: start + i + 1, rect: CGRect(x: x + i * 20, y: y, width: 20, height: 20))
        }
      )
    )
  }
  let source = try SelectionSource(
    document: document,
    rows: [
      row(0, x: 0, y: 0), row(2, x: 0, y: 22),
      row(5, x: 0, y: 60), row(8, x: 100, y: 60),
    ]
  )
  let a = CGPoint(x: 20, y: 10)
  let b = CGPoint(x: 120, y: 70)
  #expect(source.select(a, b) == 1..<9)
  #expect(source.select(b, a) == 1..<9)
  #expect(source.select(a, CGPoint(x: 20, y: 32)) == 1..<3)
  #expect(source.select(CGPoint(x: 20, y: 70), b) == 6..<9)
  #expect(source.select(CGPoint(x: 60, y: 50), b) == nil)
}

@Test func preservesComposedCharacterAtEndOfLine() throws {
  let text = "A👋🏽"
  let row = try #require(Row([
    Glyph(index: 0, end: 1, rect: CGRect(x: 0, y: 0, width: 10, height: 20)),
    Glyph(index: 1, end: text.utf16.count, rect: CGRect(x: 10, y: 0, width: 20, height: 20))
  ]))
  let source = SelectionSource(document: text, rows: [row])
  #expect(source.select(CGPoint(x: 10, y: 10), CGPoint(x: 29, y: 10)) == 1..<text.utf16.count)
}
#endif

private func sampleDocument() throws -> SelectionDocument {
  let first = CGRect(x: 0, y: 0, width: 20, height: 20)
  let second = first.offsetBy(dx: 10, dy: 50)
  return SelectionDocument([
    Fragment(id: UUID(), string: "🌱", rows: [try #require(Row([Glyph(index: 0, end: 2, rect: first)]))]),
    Fragment(id: UUID(), string: "森", rows: [try #require(Row([Glyph(index: 0, end: 1, rect: second)]))])
  ])
}

@Test func joinsFragmentsUsingUTF16Offsets() throws {
  let document = try sampleDocument()
  #expect(document.string == "🌱\n森")
  #expect(document.rows.map(\.range) == [0..<2, 3..<4])
}

#if os(iOS)
import UIKit

@MainActor @Test func selectsAcrossViewsAndClearsAfterReplacement() throws {
  let input = SelectionInput(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
  input.update(try sampleDocument())
  let start = try #require(input.closestPosition(to: CGPoint(x: 1, y: 10)))
  let end = try #require(input.closestPosition(to: CGPoint(x: 29, y: 60)))
  let range = try #require(input.textRange(from: end, to: start))
  input.selectedTextRange = range
  #expect(input.text(in: range) == "🌱\n森")
  let rects = input.selectionRects(for: range)
  #expect(rects.count == 2)
  #expect(rects.first?.containsStart == true)
  #expect(rects.last?.containsEnd == true)

  input.update(SelectionDocument([]))
  #expect(input.selectedTextRange == nil)
}

@MainActor @Test func hitTestingPrefersGlyphUnderTouchOverNearestCenter() throws {
  let input = SelectionInput(frame: CGRect(x: 0, y: 0, width: 60, height: 24))
  let row = try #require(Row([
    Glyph(index: 0, end: 2, rect: CGRect(x: 0, y: 0, width: 20, height: 24)),
    Glyph(index: 2, end: 3, rect: CGRect(x: 20, y: 0, width: 4, height: 24)),
    Glyph(index: 3, end: 4, rect: CGRect(x: 28, y: 0, width: 20, height: 24))
  ]))
  input.update(SelectionDocument([Fragment(id: nil, string: "🌱i森", rows: [row])]))

  func character(_ x: CGFloat) throws -> String? {
    let range = try #require(input.characterRange(at: CGPoint(x: x, y: 12)))
    return input.text(in: range)
  }

  #expect(try character(18) == "🌱")
  #expect(try character(20) == "i")
  #expect(try character(25) == "i")
  #expect(try character(27) == "森")
  #expect(try character(29) == "森")
  let caret = try #require(input.closestPosition(to: CGPoint(x: 29, y: 12)))
  #expect(input.offset(from: input.beginningOfDocument, to: caret) == 3)
}

@MainActor @Test func hitTestsEndHandleOnTheLineBeforeASoftWrap() throws {
  let input = SelectionInput(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
  input.receivesOnlyHandleTouches = true
  let first = try #require(Row([
    Glyph(index: 0, end: 1, rect: CGRect(x: 60, y: 100, width: 9, height: 20)),
    Glyph(index: 1, end: 2, rect: CGRect(x: 69, y: 100, width: 9, height: 20)),
  ]))
  let second = try #require(Row([
    Glyph(index: 2, end: 3, rect: CGRect(x: 60, y: 130, width: 9, height: 20))
  ]))
  input.update(SelectionDocument([Fragment(id: nil, string: "abc", rows: [first, second])]))
  let end = try #require(input.position(from: input.beginningOfDocument, offset: 2))
  input.selectedTextRange = input.textRange(from: input.beginningOfDocument, to: end)

  #expect(input.point(inside: CGPoint(x: 78, y: 125), with: nil))
  #expect(!input.point(inside: CGPoint(x: 50, y: 140), with: nil))
}
#endif

@Test func localSelectionUsesUTF16AndExcludesSeparators() throws {
  let parts = [
    Fragment(id: UUID(), string: "🎧", rows: [], tag: 17),
    Fragment(id: UUID(), string: "a😀b", rows: [], tag: 42),
  ]
  let item = try #require(parts.localSelection(4..<6))
  #expect(item.tag == 42)
  #expect(item.range == 1..<3)
  #expect((item.text as NSString).substring(with: NSRange(item.range)) == "😀")
  #expect(parts.localSelection(0..<4) == nil)
  #expect(parts.localSelection(2..<3) == nil)
  #expect(parts.localSelection(3..<3) == nil)
  #expect(parts.localSelection(3..<8) == nil)
}

@Test func spanningSelectionPreservesPartialEndsAndContext() throws {
  let parts = ["before", "a🎧", "中央", "end", "after"].map {
    Fragment(id: UUID(), string: $0, rows: [])
  }
  let span = try #require(parts.spanningSelection(8..<16))
  #expect(span.text == "🎧\n中央\nen")
  #expect(span.context == "a🎧\n中央\nend")
  #expect(parts.spanningSelection(7..<10) == nil)
  #expect(parts.spanningSelection(8..<99) == nil)
}

@Test func handlesLeaveSelectedTextToTheContent() {
  let word = CGRect(x: 100, y: 100, width: 16, height: 20)
  let shortWord = SelectionHandles(firstLine: word, lastLine: word)
  #expect(!shortWord.contains(CGPoint(x: 108, y: 110)))
  #expect(shortWord.contains(CGPoint(x: 99, y: 110)))
  #expect(shortWord.contains(CGPoint(x: 117, y: 110)))
  #expect(shortWord.contains(CGPoint(x: 100, y: 94)))
  #expect(shortWord.contains(CGPoint(x: 116, y: 126)))

  let acrossLines = SelectionHandles(
    firstLine: CGRect(x: 100, y: 100, width: 60, height: 20),
    lastLine: CGRect(x: 0, y: 160, width: 40, height: 20)
  )
  #expect(acrossLines.contains(CGPoint(x: 104, y: 110)))
  #expect(!acrossLines.contains(CGPoint(x: 120, y: 110)))
  #expect(!acrossLines.contains(CGPoint(x: 20, y: 130)))
  #expect(acrossLines.contains(CGPoint(x: 40, y: 186)))
}
