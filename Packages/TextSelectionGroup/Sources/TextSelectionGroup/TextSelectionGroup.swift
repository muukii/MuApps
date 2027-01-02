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

public struct TextSelectionAction {
  let title: String
  let systemImage: String
  let perform: @MainActor () -> Void

  public init(_ title: String, systemImage: String, perform: @escaping @MainActor () -> Void) {
    self.title = title
    self.systemImage = systemImage
    self.perform = perform
  }
}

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
  #else
  @State private var selectionSession = UUID()
  @State private var inputReference = SelectionInputReference()
  #endif

  private let selectsWordOnTap: Bool
  private let clearTrigger: Int
  private let onSelectionChanged: ((Bool) -> Void)?
  private let spanningActions: ((String, String) -> [TextSelectionAction])?
  private let actions: ((Int, String, Range<Int>) -> [TextSelectionAction])?

  /// Actions receive the tag, original string and local UTF-16 range of one SelectableText.
  /// The selection clears whenever clearTrigger changes.
  public init(
    selectsWordOnTap: Bool = false,
    clearTrigger: Int = 0,
    onSelectionChanged: ((Bool) -> Void)? = nil,
    actions: ((Int, String, Range<Int>) -> [TextSelectionAction])? = nil,
    spanningActions: ((String, String) -> [TextSelectionAction])? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.selectsWordOnTap = selectsWordOnTap
    self.clearTrigger = clearTrigger
    self.onSelectionChanged = onSelectionChanged
    self.actions = actions
    self.spanningActions = spanningActions
    self.content = content()
  }

  private func menuActions(_ range: Range<Int>) -> [TextSelectionAction] {
    if let actions, let item = fragments.localSelection(range) {
      return actions(item.tag, item.text, item.range)
    }
    guard let spanningActions, let span = fragments.spanningSelection(range) else { return [] }
    return spanningActions(span.text, span.context)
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

  private func clearSelection() {
    #if os(macOS)
    selection = 0..<0
    #else
    selectionSession = UUID()
    onSelectionChanged?(false)
    #endif
  }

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
      .onChange(of: clearTrigger) { clearSelection() }
  }

  public var body: some View {
    #if os(iOS)
    trackedContent
      .background {
        if selectsWordOnTap {
          Color.clear.contentShape(Rectangle())
        }
      }
      .gesture(
        SpatialTapGesture().onEnded { tap in
          // The overlay below has the same bounds, so the location applies to it.
          if let input = inputReference.input, input.containsText(at: tap.location) {
            input.selectWord(at: tap.location)
          } else {
            clearSelection()
          }
        },
        isEnabled: selectsWordOnTap
      )
      .gesture(WordPressGesture(reference: inputReference))
      .overlay {
        TouchSelection(
          document: SelectionDocument(fragments),
          reference: inputReference,
          selectsWordOnTap: selectsWordOnTap,
          onSelectionChanged: onSelectionChanged,
          actions: menuActions
        )
        .id(selectionSession)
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
        SpatialTapGesture(count: 2).exclusively(before: SpatialTapGesture()).onEnded { result in
          selection = 0..<0
          guard selectsWordOnTap, case .first(let tap) = result else { return }
          let document = SelectionDocument(fragments)
          guard let glyph = document.rows.first(where: { $0.bounds.contains(tap.location) })?
            .glyphs.first(where: { $0.rect.contains(tap.location) }) else { return }
          let text = document.string as NSString
          text.enumerateSubstrings(
            in: text.paragraphRange(for: NSRange(location: glyph.index, length: 0)),
            options: [.byWords, .substringNotRequired]
          ) { _, range, _, stop in
            if NSLocationInRange(glyph.index, range) {
              focused = true
              selection = range.location..<NSMaxRange(range)
              stop.pointee = true
            }
          }
        }
      )
      .onChange(of: selection.isEmpty) { _, empty in
        onSelectionChanged?(!empty)
      }
      .contextMenu {
        if !selection.isEmpty, actions != nil || spanningActions != nil {
          ForEach(menuActions(selection), id: \.title) { item in
            Button(item.title, systemImage: item.systemImage) { item.perform() }
          }
          Button("Copy", systemImage: "doc.on.doc") {
            let text = fragments.map(\.string).joined(separator: "\n") as NSString
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text.substring(with: NSRange(selection)), forType: .string)
          }
        }
      }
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
  private let tag: Int?
  @State private var id = UUID()
  #if os(macOS)
  @Environment(\.selectedRanges) private var ranges
  #endif

  public init(_ value: String, tag: Int? = nil) {
    self.tag = tag
    text = Text(verbatim: value)
    string = value
  }

  public init(_ value: AttributedString, tag: Int? = nil) {
    self.tag = tag
    text = Text(value)
    string = String(value.characters)
  }

  public var body: some View {
    text.customAttribute(SelectionContent(id: id, string: string, tag: tag))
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
