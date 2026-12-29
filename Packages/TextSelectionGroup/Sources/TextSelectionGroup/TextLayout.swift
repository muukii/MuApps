import SwiftUI

struct SelectionContent: TextAttribute {
  let id: UUID
  let string: String

  let tag: Int?

  init(id: UUID, string: String, tag: Int? = nil) {
    self.tag = tag
    self.id = id
    self.string = string
  }
}

extension Fragment {
  static func read(_ layout: Text.Layout, at origin: CGPoint) -> Fragment? {
    if let explicit = layout.first?.first?[SelectionContent.self] {
      let rows = layout.explicitRows(explicit.string, at: origin)
      return Fragment(id: explicit.id, string: explicit.string, rows: rows, tag: explicit.tag)
    }
    // A truncated line can contain the entire, invisible remainder of the text.
    guard !layout.isTruncated else {
      return nil
    }

    var string = ""
    var rows: [Row] = []
    var offset = 0
    for line in layout {
      // Text.Layout indices restart at paragraph boundaries. Anchor each visible
      // line independently and accumulate its UTF-16 length, including newlines.
      guard let part = line.sourceString else {
        return nil
      }
      if let first = line.first?.characterIndices.first,
        let row = line.row(in: part as NSString, start: first, offset: offset, at: origin)
      {
        rows.append(row)
      }
      string += part
      offset += part.utf16.count
    }
    guard !rows.isEmpty else {
      return nil
    }
    return Fragment(id: nil, string: string, rows: rows)
  }
}

private extension Text.Layout.Line {
  var sourceString: String? {
    // SwiftUI does not expose the source string. This storage path is private
    // and may change. Never join a partial set of lines if reflection fails.
    guard let fragment = Mirror(reflecting: self).descendant("_line", "nsLine", 0) as? NSTextLineFragment else {
      return nil
    }
    let range = fragment.characterRange
    let text = fragment.attributedString
    guard range.location >= 0, range.location <= text.length,
      range.length >= 0, range.length <= text.length - range.location
    else {
      return nil
    }
    return text.attributedSubstring(from: range).string
  }

  func row(in text: NSString, start: Text.Layout.CharacterIndex, offset: Int, at origin: CGPoint) -> Row? {
    // A ligature may report only its first character. Walk backwards so the
    // next glyph (or the line boundary) supplies the full UTF-16 end offset.
    var end = text.length
    while end > 0, let scalar = UnicodeScalar(text.character(at: end - 1)), CharacterSet.newlines.contains(scalar) {
      end -= 1
    }
    var glyphs: [Glyph] = []
    for run in reversed() {
      for slice in run.reversed() {
        guard let c = slice.characterIndices.first else {
          continue
        }
        let index = start.distance(to: c)
        guard index >= 0, index < text.length else {
          continue
        }
        let cluster = text.rangeOfComposedCharacterSequence(at: index)
        let rect = slice.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
        let upper = Swift.max(end, NSMaxRange(cluster))
        glyphs.append(Glyph(index: offset + cluster.location, end: offset + upper, rect: rect))
        end = cluster.location
      }
    }
    return Row(glyphs.reversed())
  }
}

private extension Text.Layout {
  func explicitRows(_ string: String, at origin: CGPoint) -> [Row] {
    guard let start = first?.first?.characterIndices.first else {
      return []
    }
    let text = string as NSString
    var paragraph = 0
    var rows: [Row] = []
    for (i, line) in enumerated() {
      guard let first = line.first?.characterIndices.first, paragraph < text.length else {
        continue
      }
      let lower = paragraph + start.distance(to: first)
      let next = i + 1 < count ? self[i + 1].first?.characterIndices.first : nil
      let upper: Int
      if let next, next > first {
        upper = paragraph + start.distance(to: next)
      } else {
        upper = NSMaxRange(text.paragraphRange(for: NSRange(location: paragraph, length: 0)))
        paragraph = upper
      }
      guard lower >= 0, lower < upper, upper <= text.length else {
        continue
      }
      let part = text.substring(with: NSRange(lower..<upper)) as NSString
      if let row = line.row(in: part, start: first, offset: lower, at: origin) {
        rows.append(row)
      }
    }
    return rows
  }
}
