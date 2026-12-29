#if os(macOS)
import AppKit

final class SelectionSource: NSObject, NSTextSelectionDataSource {
  let storage = NSTextContentStorage()
  let manager = NSTextLayoutManager()
  let rows: [Row]
  let document: NSString
  private lazy var nav = NSTextSelectionNavigation(dataSource: self)

  init(document: String, rows: [Row]) {
    self.document = document as NSString
    self.rows = rows
    super.init()
    storage.addTextLayoutManager(manager)
    storage.textStorage = NSTextStorage(string: document)
  }

  var documentRange: NSTextRange {
    storage.documentRange
  }

  func location(_ p: NSTextLocation, offsetBy d: Int) -> NSTextLocation? {
    storage.location(p, offsetBy: d)
  }

  func offset(from a: NSTextLocation, to b: NSTextLocation) -> Int {
    storage.offset(from: a, to: b)
  }

  private func pos(_ i: Int) -> NSTextLocation {
    location(documentRange.location, offsetBy: i)!
  }

  private func index(_ p: NSTextLocation) -> Int {
    offset(from: documentRange.location, to: p)
  }

  func baseWritingDirection(at p: NSTextLocation) -> NSTextSelectionNavigation.WritingDirection {
    .leftToRight
  }

  func enumerateSubstrings(from p: NSTextLocation, options: NSString.EnumerationOptions, using block: (String?, NSTextRange, NSTextRange?, UnsafeMutablePointer<ObjCBool>) -> Void) {
    let start = index(p)
    var stop: ObjCBool = false
    // NSString reserves the low byte for the enumeration unit. byLines has value zero.
    if options.rawValue & 0xff == NSString.EnumerationOptions.byLines.rawValue {
      let reverse = options.contains(.reverse)
      for step in rows.indices {
        let j = reverse ? rows.count - step - 1 : step
        let lo = rows[j].range.lowerBound
        let hi = rows[j].range.upperBound
        let after = j + 1 < rows.count ? rows[j + 1].range.lowerBound : document.length
        if reverse ? start <= lo : start >= after {
          continue
        }
        block(nil, NSTextRange(location: pos(lo), end: pos(hi))!, NSTextRange(location: pos(lo), end: pos(after)), &stop)
        if stop.boolValue {
          return
        }
      }
    } else {
      manager.enumerateSubstrings(from: p, options: options, using: block)
    }
  }

  func textRange(for g: NSTextSelection.Granularity, enclosing p: NSTextLocation) -> NSTextRange? {
    return manager.textRange(for: g, enclosing: p)
  }

  func lineFragmentRange(for point: CGPoint, inContainerAt location: NSTextLocation) -> NSTextRange? {
    guard
      let row = rows.min(by: {
        $0.distance(to: point) < $1.distance(to: point)
      })
    else {
      return nil
    }
    return NSTextRange(location: pos(row.range.lowerBound), end: pos(row.range.upperBound))
  }

  func enumerateCaretOffsetsInLineFragment(at p: NSTextLocation, using block: (CGFloat, NSTextLocation, Bool, UnsafeMutablePointer<ObjCBool>) -> Void) {
    let i = index(p)
    guard
      let row = rows.last(where: {
        $0.range.lowerBound <= i
      })
    else {
      return
    }
    var stop: ObjCBool = false
    for glyph in row.glyphs {
      block(glyph.rect.minX, pos(glyph.index), true, &stop)
      if stop.boolValue {
        return
      }
      block(glyph.rect.maxX, pos(glyph.index), false, &stop)
      if stop.boolValue {
        return
      }
    }
  }

  func select(_ start: CGPoint, _ end: CGPoint) -> Range<Int>? {
    guard
      rows.contains(where: {
        $0.bounds.insetBy(dx: -3, dy: -3).contains(start)
      })
    else {
      return nil
    }

    let bounds = rows.reduce(CGRect.null) {
      $0.union($1.bounds)
    }
    let anchors = nav.textSelections(interactingAt: start, inContainerAt: documentRange.location, anchors: [], modifiers: [], selecting: false, bounds: bounds)
    let result = nav.textSelections(interactingAt: end, inContainerAt: documentRange.location, anchors: anchors, modifiers: [.extend], selecting: true, bounds: bounds)
    guard let range = result.first?.textRanges.first else {
      return nil
    }
    let selected = NSRange(index(range.location)..<index(range.endLocation))
    guard selected.length > 0 else {
      return selected.location..<selected.location
    }

    let complete = document.rangeOfComposedCharacterSequences(for: selected)
    return complete.location..<NSMaxRange(complete)
  }
}
#endif
