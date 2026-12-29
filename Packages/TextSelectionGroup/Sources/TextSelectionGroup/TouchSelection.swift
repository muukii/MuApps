#if os(iOS)
import SwiftUI
import UIKit

struct TouchSelection: UIViewRepresentable {
  let document: SelectionDocument

  init(document: SelectionDocument) {
    self.document = document
  }

  func makeUIView(context: Context) -> SelectionInput {
    SelectionInput(frame: .zero)
  }

  func updateUIView(_ uiView: SelectionInput, context: Context) {
    uiView.update(document)
  }
}

private final class DocumentPosition: UITextPosition {
  let offset: Int
  init(_ offset: Int) {
    self.offset = offset
    super.init()
  }
}
private final class DocumentRange: UITextRange {
  let a: Int, b: Int
  init(_ i: Int, _ j: Int) {
    a = min(i, j)
    b = max(i, j)
    super.init()
  }
  override var start: UITextPosition {
    DocumentPosition(a)
  }
  override var end: UITextPosition {
    DocumentPosition(b)
  }
  override var isEmpty: Bool {
    a == b
  }
}
private final class SelectionRect: UITextSelectionRect {
  let box: CGRect
  let first: Bool, last: Bool
  init(_ r: CGRect, _ first: Bool, _ last: Bool) {
    box = r
    self.first = first
    self.last = last
    super.init()
  }
  override var rect: CGRect {
    box
  }
  override var containsStart: Bool {
    first
  }
  override var containsEnd: Bool {
    last
  }
  override var isVertical: Bool {
    false
  }
  override var writingDirection: NSWritingDirection {
    .leftToRight
  }
}
final class SelectionInput: UIView, UITextInput, UITextInteractionDelegate {
  private var rows: [Row] = []
  private var documentText: NSString = ""

  func update(_ document: SelectionDocument) {
    if documentText != document.string as NSString {
      inputDelegate?.selectionWillChange(self)
      inputDelegate?.textWillChange(self)
      selectedTextRange = nil
      documentText = document.string as NSString
      rows = document.rows
      inputDelegate?.textDidChange(self)
      inputDelegate?.selectionDidChange(self)
    } else if rows != document.rows {
      rows = document.rows
      setNeedsLayout()
    }
  }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    guard super.point(inside: point, with: event) else {
      return false
    }
    if let selection = selectedTextRange, !selection.isEmpty {
      for position in [selection.start, selection.end] {
        if caretRect(for: position).insetBy(dx: -24, dy: -28).contains(point) {
          return true
        }
      }
    }
    return rows.contains {
      $0.bounds.insetBy(dx: -3, dy: -3).contains(point)
    }
  }

  let interaction = UITextInteraction(for: .nonEditable)
  override init(frame: CGRect) {
    super.init(frame: frame)
    interaction.textInput = self
    interaction.delegate = self
    addInteraction(interaction)
  }

  required init?(coder: NSCoder) {
    return nil
  }
  override var canBecomeFirstResponder: Bool {
    true
  }

  func interactionWillBegin(_ interaction: UITextInteraction) {
    becomeFirstResponder()
  }
  weak var inputDelegate: UITextInputDelegate?
  lazy var tokenizer: UITextInputTokenizer = UITextInputStringTokenizer(textInput: self)
  var selectedTextRange: UITextRange?
  var markedTextRange: UITextRange? {
    nil
  }
  var markedTextStyle: [NSAttributedString.Key: Any]?
  var hasText: Bool {
    documentText.length > 0
  }
  var beginningOfDocument: UITextPosition {
    DocumentPosition(0)
  }
  var endOfDocument: UITextPosition {
    DocumentPosition(documentText.length)
  }

  private func utf16Offset(_ p: UITextPosition) -> Int {
    min(documentText.length, max(0, (p as? DocumentPosition)?.offset ?? 0))
  }

  func text(in r: UITextRange) -> String? {
    let range = NSRange(utf16Offset(r.start)..<utf16Offset(r.end))
    return documentText.substring(with: range)
  }
  // UITextInput requires these editing methods even for a non-editable interaction.

  func replace(_ range: UITextRange, withText text: String) {
  }

  func insertText(_ text: String) {
  }

  func deleteBackward() {
  }

  func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
  }

  func unmarkText() {
  }

  func textRange(from a: UITextPosition, to b: UITextPosition) -> UITextRange? {
    DocumentRange(utf16Offset(a), utf16Offset(b))
  }

  func position(from p: UITextPosition, offset: Int) -> UITextPosition? {
    let i = utf16Offset(p) + offset
    return (0...documentText.length).contains(i) ? DocumentPosition(i) : nil
  }

  func position(from p: UITextPosition, in d: UITextLayoutDirection, offset: Int) -> UITextPosition? {
    position(from: p, offset: d == .left || d == .up ? -offset : offset)
  }

  func compare(_ a: UITextPosition, to b: UITextPosition) -> ComparisonResult {
    utf16Offset(a) < utf16Offset(b) ? .orderedAscending : utf16Offset(a) == utf16Offset(b) ? .orderedSame : .orderedDescending
  }

  func offset(from a: UITextPosition, to b: UITextPosition) -> Int {
    utf16Offset(b) - utf16Offset(a)
  }

  func position(within r: UITextRange, farthestIn d: UITextLayoutDirection) -> UITextPosition? {
    d == .left || d == .up ? r.start : r.end
  }

  func characterRange(byExtending p: UITextPosition, in d: UITextLayoutDirection) -> UITextRange? {
    guard let q = position(from: p, in: d, offset: 1) else {
      return nil
    }
    return DocumentRange(utf16Offset(p), utf16Offset(q))
  }

  func baseWritingDirection(for position: UITextPosition, in direction: UITextStorageDirection) -> NSWritingDirection {
    .leftToRight
  }

  func setBaseWritingDirection(_ writingDirection: NSWritingDirection, for range: UITextRange) {
  }

  func firstRect(for range: UITextRange) -> CGRect {
    selectionRects(for: range).first?.rect ?? caretRect(for: range.start)
  }

  func caretRect(for p: UITextPosition) -> CGRect {
    let i = utf16Offset(p)
    guard
      let cell = rows.last(where: {
        $0.range.lowerBound <= i
      })?.glyphs.last(where: {
        $0.index <= i
      })
    else {
      return .zero
    }
    let r = cell.rect
    return CGRect(x: i == cell.index ? r.minX : r.maxX, y: r.minY, width: 2, height: r.height)
  }

  func selectionRects(for range: UITextRange) -> [UITextSelectionRect] {
    let lo = utf16Offset(range.start), hi = utf16Offset(range.end)
    let boxes = rows.compactMap { row -> CGRect? in
      let hit = row.glyphs.filter {
        $0.index < hi && $0.end > lo
      }
      guard let a = hit.first, let b = hit.last else {
        return nil
      }
      return a.rect.union(b.rect)
    }
    return boxes.enumerated().map {
      SelectionRect($0.element, $0.offset == 0, $0.offset == boxes.count - 1)
    }
  }

  func nearest(_ p: CGPoint) -> Glyph? {
    for row in rows where row.bounds.contains(p) {
      if let hit = row.glyphs.first(where: { glyph in
        glyph.rect.contains(p)
      }) {
        return hit
      }
    }

    return rows.min {
      $0.distance(to: p) < $1.distance(to: p)
    }?.glyphs.min {
      $0.rect.squaredDistance(to: p) < $1.rect.squaredDistance(to: p)
    }
  }

  func closestPosition(to p: CGPoint) -> UITextPosition? {
    guard let c = nearest(p) else {
      return nil
    }
    return DocumentPosition(p.x > c.rect.midX ? c.end : c.index)
  }

  func closestPosition(to p: CGPoint, within r: UITextRange) -> UITextPosition? {
    guard let c = closestPosition(to: p) else {
      return nil
    }
    return DocumentPosition(min(utf16Offset(r.end), max(utf16Offset(r.start), utf16Offset(c))))
  }

  func characterRange(at p: CGPoint) -> UITextRange? {
    guard let c = nearest(p) else {
      return nil
    }
    return DocumentRange(c.index, c.end)
  }

  override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
    action == #selector(copy(_:)) && selectedTextRange?.isEmpty == false
  }

  override func copy(_ sender: Any?) {
    if let r = selectedTextRange {
      let range = NSRange(utf16Offset(r.start)..<utf16Offset(r.end))
      UIPasteboard.general.string = documentText.substring(with: documentText.rangeOfComposedCharacterSequences(for: range))
    }
  }
}
#endif
