import SwiftUI

extension View {
  /// Excludes this subtree from selection and copying by an enclosing TextSelectionGroup.
  /// Passing false leaves the subtree unchanged, including any exclusions inside it.
  public func textSelectionDisabled(_ disabled: Bool) -> some View {
    transformPreference(Text.LayoutKey.self) { layouts in
      if disabled {
        layouts.removeAll()
      }
    }
  }
}

enum Fragments: PreferenceKey {
  static let defaultValue: [Fragment] = []
  static func reduce(value: inout [Fragment], nextValue: () -> [Fragment]) {
    value.append(contentsOf: nextValue())
  }
}

#if os(macOS)
private extension EnvironmentValues {
  @Entry var selectedRanges: [UUID: Range<Int>] = [:]
}
#endif

/// Groups Text and SelectableText descendants in view order, with a newline between each pair.
/// Plain Text requires SwiftUI storage inspection. Truncated or unreadable Text is skipped.
/// Use SelectableText to provide the string directly.
public struct TextSelectionGroup<Content: View>: View {
  private let content: Content
  @State private var fragments: [Fragment] = []
  #if os(macOS)
  @State private var source: SelectionSource?
  @State private var selection = 0..<0
  @FocusState private var focused: Bool
  #endif

  public init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  #if os(macOS)
  private var ranges: [UUID: Range<Int>] {
    guard !selection.isEmpty else {
      return [:]
    }
    var result: [UUID: Range<Int>] = [:]
    var offset = 0
    for part in fragments {
      let end = offset + part.string.utf16.count
      let intersection = selection.clamped(to: offset..<end)
      if let id = part.id, !intersection.isEmpty {
        result[id] = (intersection.lowerBound - offset)..<(intersection.upperBound - offset)
      }
      offset = end + 1
    }
    return result
  }

  #endif

  private var trackedContent: some View {
    content
      // A nested group owns its measurements and coordinate system.
      .transformPreference(Fragments.self) { parts in
        parts.removeAll()
      }
      .overlayPreferenceValue(Text.LayoutKey.self) { items in
        GeometryReader { proxy in
          let parts = items.compactMap { item in
            Fragment.read(item.layout, at: proxy[item.origin])
          }
          Color.clear.preference(key: Fragments.self, value: parts)
        }
        .allowsHitTesting(false)
      }
      .textSelectionDisabled(true)
      .onPreferenceChange(Fragments.self) { parts in
        #if os(macOS)
        if fragments.map(\.id) != parts.map(\.id) || fragments.map(\.string) != parts.map(\.string) {
          selection = 0..<0
        }
        source = nil
        #endif
        fragments = parts
      }
  }

  public var body: some View {
    #if os(iOS)
    trackedContent.overlay {
      TouchSelection(document: SelectionDocument(fragments))
    }
    #else
    trackedContent
      .overlay {
        if !selection.isEmpty {
          Canvas { context, _ in
            var offset = 0
            for part in fragments {
              if part.id == nil {
                let range = (selection.lowerBound - offset)..<(selection.upperBound - offset)
                context.highlight(part.rows, range: range)
              }
              offset += part.string.utf16.count + 1
            }
          }
          .allowsHitTesting(false)
        }
      }
      .environment(\.selectedRanges, ranges)
      .focusable(true, interactions: .edit)
      .focusEffectDisabled()
      .focused($focused)
      .onChange(of: focused) {
        if !focused {
          selection = 0..<0
        }
      }
      .simultaneousGesture(
        DragGesture(minimumDistance: 2).onChanged { drag in
          if source == nil {
            let document = SelectionDocument(fragments)
            source = SelectionSource(document: document.string, rows: document.rows)
          }
          guard let source, let range = source.select(drag.startLocation, drag.location) else {
            return
          }
          focused = true
          selection = range
        }
      )
      .simultaneousGesture(
        TapGesture().onEnded {
          selection = 0..<0
        }
      )
      .onCopyCommand(
        perform: selection.isEmpty
          ? nil
          : {
            self.copySelection()
          }
      )
    #endif
  }

  #if os(macOS)
  private func copySelection() -> [NSItemProvider] {
    let document = fragments.map(\.string).joined(separator: "\n") as NSString
    return [NSItemProvider(object: document.substring(with: NSRange(selection)) as NSString)]
  }
  #endif
}

public struct SelectableText: View {
  private let text: Text
  private let string: String
  @State private var id = UUID()
  #if os(macOS)
  @Environment(\.selectedRanges) private var ranges
  #endif

  public init(_ value: String) {
    text = Text(verbatim: value)
    string = value
  }

  public init(_ value: AttributedString) {
    text = Text(value)
    string = String(value.characters)
  }

  public var body: some View {
    text.customAttribute(SelectionContent(id: id, string: string))
      #if os(macOS)
      // Draw inside the child so nested scroll views clip its highlight.
      .overlayPreferenceValue(Text.LayoutKey.self) { items in
        if let range = ranges[id], let item = items.first {
          GeometryReader { proxy in
            if let part = Fragment.read(item.layout, at: proxy[item.origin]) {
              Canvas { context, _ in
                context.highlight(part.rows, range: range)
              }
            }
          }
          .allowsHitTesting(false)
        }
      }
      #endif
  }
}

#if os(macOS)
private extension GraphicsContext {
  mutating func highlight(_ rows: [Row], range: Range<Int>) {
    for row in rows where range.overlaps(row.range) {
      for glyph in row.glyphs where range.overlaps(glyph.index..<glyph.end) {
        fill(Path(glyph.rect), with: .color(Color(nsColor: .selectedTextBackgroundColor).opacity(0.55)))
      }
    }
  }
}
#endif
