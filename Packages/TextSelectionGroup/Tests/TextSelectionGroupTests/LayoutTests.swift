import SwiftUI
import Testing
@testable import TextSelectionGroup

@MainActor
private final class LayoutCapture {
  var parts: [Fragment] = []

  func capture(_ value: [Fragment]) {
    parts = value
  }
}

@MainActor
private func render<Content: View>(_ content: Content) -> [Fragment] {
  let capture = LayoutCapture()
  let root = TextSelectionGroup {
    content
  }
  .overlayPreferenceValue(Fragments.self) { parts in
    let _ = capture.capture(parts)
    Color.clear
  }
  let renderer = ImageRenderer(content: root.frame(width: 220, height: 480))
  _ = renderer.cgImage
  return capture.parts
}

@MainActor @Test func readsMixedTextOnceInViewOrder() throws {
  let parts = render(
    VStack(alignment: .leading) {
      Text("**Title**")
      Label("Open link", systemImage: "link")
        .textSelectionDisabled(true)
      HStack {
        SelectableText(AttributedString("🌱"))
        Text(verbatim: "森")
      }
      Text("上の行\n下の行")
    }
  )
  #expect(parts.map(\.string) == ["Title", "🌱", "森", "上の行\n下の行"])
  #expect(parts.compactMap(\.id).count == 1)
  let document = SelectionDocument(parts)
  #expect(document.rows.map(\.range) == [0..<5, 6..<8, 9..<10, 11..<14, 15..<18])
  let start = try #require(document.rows.first?.glyphs.dropFirst().first?.rect)
  let end = try #require(document.rows.last?.glyphs.first?.rect)
  let a = CGPoint(x: start.minX, y: start.midY)
  let b = CGPoint(x: end.maxX, y: end.midY)
  #if os(macOS)
  let source = SelectionSource(document: document.string, rows: document.rows)
  let range = try #require(source.select(a, b))
  let copied = (document.string as NSString).substring(with: NSRange(range))
  #else
  let input = SelectionInput(frame: CGRect(x: 0, y: 0, width: 220, height: 480))
  input.update(document)
  let first = try #require(input.closestPosition(to: a))
  let last = try #require(input.closestPosition(to: b))
  let range = try #require(input.textRange(from: first, to: last))
  let copied = input.text(in: range)
  #endif
  #expect(copied == "itle\n🌱\n森\n上の行\n下")
}

@MainActor @Test func skipsTruncatedTextAndPreservesWrapping() throws {
  let value = "今日は晴れ🌱です。明日も晴れるといいですね。"
  let parts = render(
    VStack {
      Text(value).lineLimit(1)
      Text(value).fixedSize(horizontal: false, vertical: true)
      SelectableText("上の行\n下の行")
    }.frame(width: 100)
  )
  #expect(parts.map(\.string) == [value, "上の行\n下の行"])
  let wrapped = try #require(parts.first)
  #expect(wrapped.rows.count > 1)
  #expect(wrapped.rows.last?.range.upperBound == value.utf16.count)
  #expect(parts.last?.rows.last?.range == 4..<7)
}

@MainActor @Test func plainTextPreservesRepeatedViewsAndEmoji() {
  let parts = render(
    VStack {
      Text("🌱森")
      Text("🌱森")
    }
  )
  let document = SelectionDocument(parts)
  #expect(document.string == "🌱森\n🌱森")
  #expect(document.rows.map(\.range) == [0..<3, 4..<7])
}

@MainActor @Test func nestedGroupsOwnTheirText() {
  let parts = render(
    VStack {
      Text("Before")
      TextSelectionGroup {
        VStack {
          Text("Inner")
          SelectableText("Also inner")
        }
      }
      Text("After")
    }
  )
  #expect(parts.map(\.string) == ["Before", "After"])
}

@MainActor @Test func includesTrailingLigature() {
  let parts = render(
    VStack {
      Text("fi ffi")
      SelectableText("fi ffi")
    }.font(.custom("Hoefler Text", size: 18))
  )
  #expect(parts.map {
    $0.rows.last?.range.upperBound
  } == [6, 6])
}

@MainActor @Test func disabledSubtreesLeaveNoGapsInCopiedText() {
  let parts = render(
    VStack {
      Text("Before").textSelectionDisabled(false)
      Text("Skip").textSelectionDisabled(true)
      HStack {
        Text("Action")
        SelectableText("Details").textSelectionDisabled(false)
      }
      .textSelectionDisabled(true)
      SelectableText("After")
    }
    .textSelectionDisabled(false)
  )

  let document = SelectionDocument(parts)
  #expect(document.string == "Before\nAfter")
  #expect(document.rows.map(\.range) == [0..<6, 7..<12])
}
