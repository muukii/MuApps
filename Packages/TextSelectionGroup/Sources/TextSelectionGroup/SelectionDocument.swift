import Foundation

struct Glyph: Equatable, Sendable {
  let index: Int
  let end: Int
  let rect: CGRect

  init(index: Int, end: Int, rect: CGRect) {
    self.index = index
    self.end = end
    self.rect = rect
  }
}

struct Row: Equatable, Sendable {
  let glyphs: [Glyph]
  let bounds: CGRect
  let range: Range<Int>

  init?(_ glyphs: [Glyph]) {
    guard let first = glyphs.first, let last = glyphs.last else {
      return nil
    }
    self.glyphs = glyphs
    bounds = glyphs.reduce(CGRect.null) {
      $0.union($1.rect)
    }
    guard first.index < last.end else {
      return nil
    }
    range = first.index..<last.end
  }

  func distance(to point: CGPoint) -> CGFloat {
    bounds.squaredDistance(to: point)
  }
}

extension CGRect {
  func squaredDistance(to point: CGPoint) -> CGFloat {
    let dx = Swift.max(0, minX - point.x, point.x - maxX)
    let dy = Swift.max(0, minY - point.y, point.y - maxY)
    return dx * dx + dy * dy
  }
}

struct Fragment: Equatable, Sendable {
  let id: UUID?
  let string: String
  let rows: [Row]

  init(id: UUID?, string: String, rows: [Row]) {
    self.id = id
    self.string = string
    self.rows = rows
  }
}

struct SelectionDocument: Equatable {
  let string: String
  let rows: [Row]

  init(_ fragments: [Fragment]) {
    var offset = 0
    var rows: [Row] = []
    for fragment in fragments {
      for line in fragment.rows {
        if let row = Row(
          line.glyphs.map({
            Glyph(index: $0.index + offset, end: $0.end + offset, rect: $0.rect)
          })
        ) {
          rows.append(row)
        }
      }
      offset += fragment.string.utf16.count + 1
    }
    self.rows = rows
    self.string = fragments.map(\.string).joined(separator: "\n")
  }
}
