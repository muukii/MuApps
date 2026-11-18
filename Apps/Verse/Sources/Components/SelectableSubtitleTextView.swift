import VerseLibrary
//
//  SelectableSubtitleTextView.swift
//  YouTubeSubtitle
//
//  Created by Claude on 2025/12/10.
//

import CoreMedia
import NaturalLanguage
import SwiftUI

#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - SelectableSubtitleTextView

/// A selectable subtitle text view that supports:
/// - Text selection (long-press on iOS, drag or double-click on macOS)
/// - Word tap detection (iOS)
/// - Time-based highlighting for audio transcription
/// - "Split Here" and "Ask ChatGPT" in the selection menu
///
/// Backed by `UITextView` on iOS and `NSTextView` on macOS; the attributed
/// string and highlight logic are shared.
///
/// Performance optimized: Uses NSMutableAttributedString directly
/// to avoid AttributedString conversion overhead on every update.
struct SelectableSubtitleTextView {

  // MARK: - Content Enum

  /// Represents the content to display, either plain text or timed words.
  enum Content {
    /// Plain text with cell-level timing for highlight calculation.
    case plainText(text: String, startTime: Double, endTime: Double)
    /// Timed words with per-word timing embedded in WordTiming.
    case timedWords([Subtitle.WordTiming])

    /// Convenience initializer for automatic selection based on wordTimings availability.
    init(text: String, wordTimings: [Subtitle.WordTiming]?, startTime: Double = 0, endTime: Double = 0) {
      if let wordTimings, !wordTimings.isEmpty {
        self = .timedWords(wordTimings)
      } else {
        self = .plainText(text: text, startTime: startTime, endTime: endTime)
      }
    }

    /// The text to display, derived from the content.
    var displayText: String {
      switch self {
      case .plainText(let text, _, _):
        return text
      case .timedWords(let timings):
        return timings.map(\.text).joined(separator: " ")
      }
    }
  }

  // MARK: - Properties

  /// The content to display (plain text or timed words).
  let content: Content

  /// Current playback time for highlighting.
  /// The word containing this time will be highlighted.
  var highlightTime: CMTime?

  /// Font to apply to the text.
  var font: PlatformFont

  /// Text color.
  var textColor: PlatformColor

  /// Color for played (past) text in karaoke-style highlighting.
  var playedTextColor: PlatformColor

  /// Color for unplayed (future) text in karaoke-style highlighting.
  var unplayedTextColor: PlatformColor

  /// Line spacing between lines of text.
  var lineSpacing: CGFloat

  var isSingleLine: Bool

  /// Current playback time in seconds. Used to determine past/future when highlightTime is nil.
  var playbackTime: Double?

  /// Callback when text selection changes. Returns selected text or nil if no selection.
  var onSelectionChanged: ((String?) -> Void)?

  /// Callback when "Ask ChatGPT" is selected from the context menu.
  var onAskChatGPT: ((String) -> Void)?

  /// Callback when the user chooses to split the cue at a text selection.
  var onSplit: ((Subtitle.TextSelection) -> Void)?

  // MARK: - Initializer

  /// Primary initializer using Content enum.
  init(
    content: Content,
    highlightTime: CMTime? = nil,
    font: PlatformFont = .preferredFont(forTextStyle: .body),
    textColor: PlatformColor = .primaryText,
    playedTextColor: PlatformColor = .primaryText,
    unplayedTextColor: PlatformColor = .secondaryText,
    lineSpacing: CGFloat = 0,
    isSingleLine: Bool = false,
    playbackTime: Double? = nil,
    onSelectionChanged: ((String?) -> Void)? = nil,
    onAskChatGPT: ((String) -> Void)? = nil,
    onSplit: ((Subtitle.TextSelection) -> Void)? = nil
  ) {
    self.content = content
    self.highlightTime = highlightTime
    self.font = font
    self.textColor = textColor
    self.playedTextColor = playedTextColor
    self.unplayedTextColor = unplayedTextColor
    self.lineSpacing = lineSpacing
    self.isSingleLine = isSingleLine
    self.playbackTime = playbackTime
    self.onSelectionChanged = onSelectionChanged
    self.onAskChatGPT = onAskChatGPT
    self.onSplit = onSplit
  }


  var highlightedRange: NSRange? {
    guard let highlightTime, highlightTime.isValid else { return nil }
    let ranges = buildWordRanges()
    if ranges.isEmpty {
      return NSRange(location: 0, length: content.displayText.utf16.count)
    }
    guard let index = currentWordIndex(in: ranges) else { return nil }
    return ranges[index].nsRange
  }

  /// Uses the same TextKit layout and insets as the single-line platform views.
  func highlightFrame(for range: NSRange) -> CGRect {
    let string = buildAttributedString(wordRanges: buildWordRanges())
    let storage = NSTextStorage(attributedString: string)
    let manager = NSLayoutManager()
    let container = NSTextContainer(size: CGSize(width: ceil(string.size().width), height: .greatestFiniteMagnitude))
    container.lineFragmentPadding = 0
    container.maximumNumberOfLines = 1
    container.lineBreakMode = .byClipping
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    manager.ensureLayout(for: container)
    let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
    return manager.boundingRect(forGlyphRange: glyphs, in: container)
      .offsetBy(dx: 2, dy: 1)
  }

  // MARK: - Private Methods

  private func currentWordIndex(in ranges: [WordRange]) -> Int? {
    guard let highlightTime, highlightTime.isValid else { return nil }
    return binarySearchWord(in: ranges, for: highlightTime.seconds)
  }

  /// Builds the complete attributed string with karaoke-style coloring
  private func buildAttributedString(wordRanges: [WordRange]) -> NSAttributedString {
    // Keep UTF-16 offsets intact for selection-based splitting and word timings.
    let displayText = isSingleLine
      ? content.displayText.components(separatedBy: .newlines).joined(separator: " ")
      : content.displayText

    let paragraphStyle = NSMutableParagraphStyle()
    paragraphStyle.lineSpacing = lineSpacing

    let attributes: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: textColor,
      .paragraphStyle: paragraphStyle
    ]

    let string = NSMutableAttributedString(string: displayText, attributes: attributes)

    if isSingleLine, let highlightedRange, highlightedRange.length > 0 {
      // Thicken the glyphs without shifting the surrounding text as playback moves.
      string.addAttribute(.strokeWidth, value: -4.0, range: highlightedRange)
    }

    // If no word timings (plain text), apply whole-text coloring based on playbackTime vs startTime
    if wordRanges.isEmpty {
      if let playbackTime, case .plainText(_, let startTime, _) = content {
        let isPastOrCurrentCell = playbackTime >= startTime
        let fullRange = NSRange(location: 0, length: string.length)
        let color = isPastOrCurrentCell ? playedTextColor : unplayedTextColor
        string.addAttribute(.foregroundColor, value: color, range: fullRange)
      }
      return string
    }

    // Find current word index based on highlightTime
    let currentIndex = currentWordIndex(in: wordRanges)

    // Find the last word that has been completely played (for gap handling)
    let lastPlayedWordIndex: Int?
    if let playbackTime {
      lastPlayedWordIndex = wordRanges.lastIndex { playbackTime >= $0.endTime }
    } else {
      lastPlayedWordIndex = nil
    }

    // Apply colors to all words based on current position
    for (index, wordRange) in wordRanges.enumerated() {
      guard wordRange.nsRange.location + wordRange.nsRange.length <= string.length else { continue }

      if let current = currentIndex {
        // Current cell with word-level highlighting (within a word's time range)
        if index <= current {
          // Played (past or current word)
          string.addAttribute(.foregroundColor, value: playedTextColor, range: wordRange.nsRange)
        } else {
          // Unplayed (future word)
          string.addAttribute(.foregroundColor, value: unplayedTextColor, range: wordRange.nsRange)
        }
      } else if let lastPlayed = lastPlayedWordIndex, index <= lastPlayed {
        // In a gap between words, but this word has already been played
        string.addAttribute(.foregroundColor, value: playedTextColor, range: wordRange.nsRange)
      } else {
        // Future cell, before first word, or in gap but word not yet played
        string.addAttribute(.foregroundColor, value: unplayedTextColor, range: wordRange.nsRange)
      }
    }

    return string
  }

  /// Builds word ranges for efficient highlight lookup
  private func buildWordRanges() -> [WordRange] {
    guard case .timedWords(let wordTimings) = content else { return [] }

    var ranges: [WordRange] = []
    var currentLocation = 0

    for timing in wordTimings {
      // UITextView and NSRange use UTF-16 offsets, not grapheme counts.
      let length = timing.text.utf16.count
      let range = NSRange(location: currentLocation, length: length)
      ranges.append(WordRange(
        nsRange: range,
        startTime: timing.startTime,
        endTime: timing.endTime
      ))
      // Add 1 for space between words
      currentLocation += length + 1
    }

    return ranges
  }

  /// Binary search to find the word containing the given time
  private func binarySearchWord(in ranges: [WordRange], for time: Double) -> Int? {
    guard !ranges.isEmpty else { return nil }

    var low = 0
    var high = ranges.count - 1

    while low <= high {
      let mid = (low + high) / 2
      let range = ranges[mid]

      if time >= range.startTime && time < range.endTime {
        return mid
      } else if time < range.startTime {
        high = mid - 1
      } else {
        low = mid + 1
      }
    }

    return nil
  }

  // MARK: - WordRange

  struct WordRange {
    let nsRange: NSRange
    let startTime: Double
    let endTime: Double
  }

  /// Whether splitting at `range` leaves text on both sides of the cut.
  static func canSplit(text: String, at range: NSRange) -> Bool {
    guard let selectedRange = Range(range, in: text) else { return false }
    let upperText = text[..<selectedRange.lowerBound]
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let lowerText = text[selectedRange.lowerBound...]
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return !upperText.isEmpty && !lowerText.isEmpty
  }

  /// Title of the selection-menu action that splits a cue.
  static var splitActionTitle: String {
    String(
      localized: "Split Here",
      comment: "Text selection menu action that splits a subtitle cue before the selected text."
    )
  }
}

// MARK: - iOS

#if os(iOS)
extension SelectableSubtitleTextView: UIViewRepresentable {

  func makeUIView(context: Context) -> UITextView {
    let textStorage = NSTextStorage()
    let layoutManager = NSLayoutManager()

    let textContainer = NSTextContainer(size: .zero)
    textContainer.widthTracksTextView = true
    textContainer.lineFragmentPadding = 0

    layoutManager.addTextContainer(textContainer)
    textStorage.addLayoutManager(layoutManager)

    let textView = UITextView(frame: .zero, textContainer: textContainer)
    textView.isEditable = false
    textView.isScrollEnabled = false
    textView.backgroundColor = .clear
    textView.textContainerInset = UIEdgeInsets(top: 1, left: 2, bottom: 0, right: 2)
    textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    textView.delegate = context.coordinator

    // Single tap gesture for word detection
    let tapGesture = UITapGestureRecognizer(
      target: context.coordinator,
      action: #selector(Coordinator.handleTap(_:))
    )
    tapGesture.delegate = context.coordinator

    // Make tap gesture require long press gestures to fail first
    for gesture in textView.gestureRecognizers ?? [] {
      if let longPress = gesture as? UILongPressGestureRecognizer {
        tapGesture.require(toFail: longPress)
      }
    }

    textView.addGestureRecognizer(tapGesture)

    return textView
  }

  func updateUIView(_ textView: UITextView, context: Context) {
    let coordinator = context.coordinator

    textView.textContainer.maximumNumberOfLines = isSingleLine ? 1 : 0
    textView.textContainer.lineBreakMode = isSingleLine ? .byClipping : .byWordWrapping

    coordinator.onSelectionChanged = self.onSelectionChanged
    coordinator.onAskChatGPT = self.onAskChatGPT
    coordinator.onSplit = self.onSplit

    // Build word ranges
    let wordRanges = buildWordRanges()

    // Build and apply attributed string
    let displayString = buildAttributedString(wordRanges: wordRanges)

    if !textView.textStorage.isEqual(to: displayString) {
      let isSameText = textView.text == displayString.string
      let selectedRange = textView.selectedRange
      textView.textStorage.setAttributedString(displayString)
      if isSameText {
        textView.selectedRange = selectedRange
      }
      textView.invalidateIntrinsicContentSize()
    }
  }

  func sizeThatFits(
    _ proposal: ProposedViewSize,
    uiView textView: UITextView,
    context: Context
  ) -> CGSize? {
    if isSingleLine {
      let size = textView.attributedText.size()
      let inset = textView.textContainerInset
      return CGSize(
        width: ceil(size.width) + inset.left + inset.right,
        height: ceil(size.height) + inset.top + inset.bottom
      )
    }
    let width = proposal.width ?? UIView.layoutFittingExpandedSize.width
    let size = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    return CGSize(width: width, height: size.height)
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(onAskChatGPT: onAskChatGPT, onSplit: onSplit)
  }

  // MARK: - Coordinator

  final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
    var onSelectionChanged: ((String?) -> Void)?
    var onAskChatGPT: ((String) -> Void)?
    var onSplit: ((Subtitle.TextSelection) -> Void)?

    // Track previous selected text to avoid redundant callbacks
    private var lastSelectedText: String?

    init(
      onAskChatGPT: ((String) -> Void)?,
      onSplit: ((Subtitle.TextSelection) -> Void)?
    ) {
      self.onAskChatGPT = onAskChatGPT
      self.onSplit = onSplit
    }

    @objc func handleTap(_ gesture: UITapGestureRecognizer) {
      guard let textView = gesture.view as? UITextView else { return }
      let point = gesture.location(in: textView)

      if let position = textView.closestPosition(to: point),
        let range = textView.tokenizer.rangeEnclosingPosition(
          position, with: .word, inDirection: UITextDirection.storage(.forward)
        )
      {
        let word = textView.text(in: range) ?? ""
        if !word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
          // Set selection range instead of showing popup
          let start = textView.offset(from: textView.beginningOfDocument, to: range.start)
          let end = textView.offset(from: textView.beginningOfDocument, to: range.end)
          textView.selectedRange = NSRange(location: start, length: end - start)
        }
      }
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      true
    }

    // MARK: - UITextViewDelegate

    func textViewDidChangeSelection(_ textView: UITextView) {
      let selectedRange = textView.selectedRange
      let hasSelection = selectedRange.length > 0

      // Snap selection to word boundaries
      if hasSelection, !isAdjustingSelection {
        snapSelectionToWordBoundaries(textView)
      }

      // Extract selected text
      let selectedText: String?
      if hasSelection,
         let text = textView.text,
         let swiftRange = Range(textView.selectedRange, in: text) {
        let extracted = String(text[swiftRange])
        selectedText = extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : extracted
      } else {
        selectedText = nil
      }

      // Only notify when selection actually changes
      if selectedText != lastSelectedText {
        lastSelectedText = selectedText
        onSelectionChanged?(selectedText)
      }
    }

    /// Flag to prevent recursive selection adjustment
    private var isAdjustingSelection = false

    /// Snaps the current selection to word boundaries
    private func snapSelectionToWordBoundaries(_ textView: UITextView) {
      let selectedRange = textView.selectedRange
      guard selectedRange.length > 0,
            let text = textView.text else { return }

      let newRange = WordBoundary.snapToWordBoundaries(in: text, range: selectedRange)

      // Only adjust if the range actually changed
      if newRange != selectedRange && newRange.length > 0 {
        isAdjustingSelection = true
        textView.selectedRange = newRange
        isAdjustingSelection = false
      }
    }

    func textView(
      _ textView: UITextView,
      editMenuForTextInRanges ranges: [NSValue],
      suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
      guard ranges.count == 1 else {
        return UIMenu(children: suggestedActions)
      }

      let range = ranges[0].rangeValue

      // Extract selected text
      guard range.length > 0,
            let text = textView.text,
            let swiftRange = Range(range, in: text) else {
        return UIMenu(children: suggestedActions)
      }

      let selectedText = String(text[swiftRange])
        .trimmingCharacters(in: .whitespacesAndNewlines)

      guard !selectedText.isEmpty else {
        return UIMenu(children: suggestedActions)
      }

      var customActions: [UIMenuElement] = []

      if SelectableSubtitleTextView.canSplit(text: text, at: range) {
        let selection = Subtitle.TextSelection(
          utf16Range: range.location..<(range.location + range.length)
        )
        let splitItem = UIAction(
          title: SelectableSubtitleTextView.splitActionTitle,
          image: UIImage(systemName: "scissors")
        ) { [weak self] _ in
          self?.onSplit?(selection)
        }
        customActions.append(splitItem)
      }

      let askItem = UIAction(
        title: "Ask ChatGPT",
        image: UIImage(systemName: "sparkle.magnifyingglass")
      ) { [weak self] _ in
        self?.onAskChatGPT?(selectedText)
      }
      customActions.append(askItem)

      // Add custom action before system actions
      var allActions = customActions
      allActions.append(contentsOf: suggestedActions)

      return UIMenu(children: allActions)
    }
  }
}
#endif

// MARK: - macOS

#if os(macOS)
extension SelectableSubtitleTextView: NSViewRepresentable {

  func makeNSView(context: Context) -> NSTextView {
    let textView = SubtitleNSTextView()
    textView.isEditable = false
    textView.isSelectable = true
    textView.usesFontPanel = false
    textView.drawsBackground = false
    textView.isVerticallyResizable = false
    textView.isHorizontallyResizable = false
    textView.textContainerInset = NSSize(width: 2, height: 1)
    textView.textContainer?.lineFragmentPadding = 0
    textView.textContainer?.widthTracksTextView = true
    textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    textView.delegate = context.coordinator
    return textView
  }

  func updateNSView(_ textView: NSTextView, context: Context) {
    let coordinator = context.coordinator
    textView.textContainer?.maximumNumberOfLines = isSingleLine ? 1 : 0
    textView.textContainer?.lineBreakMode = isSingleLine ? .byClipping : .byWordWrapping
    coordinator.onSelectionChanged = onSelectionChanged
    coordinator.onAskChatGPT = onAskChatGPT
    coordinator.onSplit = onSplit

    let displayString = buildAttributedString(wordRanges: buildWordRanges())
    guard let textStorage = textView.textStorage, !textStorage.isEqual(to: displayString) else {
      return
    }

    // Highlight updates re-color the same text every tick; keep the user's
    // selection across them instead of collapsing it.
    let isSameText = textStorage.string == displayString.string
    let selectedRanges = textView.selectedRanges
    textStorage.setAttributedString(displayString)
    if isSameText {
      textView.selectedRanges = selectedRanges
    }
  }

  func sizeThatFits(
    _ proposal: ProposedViewSize,
    nsView textView: NSTextView,
    context: Context
  ) -> CGSize? {
    let inset = textView.textContainerInset
    let text = textView.attributedString()
    if isSingleLine {
      let size = text.size()
      return CGSize(width: ceil(size.width) + inset.width * 2, height: ceil(size.height) + inset.height * 2)
    }
    let width: CGFloat
    if let proposedWidth = proposal.width, proposedWidth.isFinite {
      width = proposedWidth
    } else {
      width = ceil(text.size().width) + inset.width * 2
    }
    let bounds = text.boundingRect(
      with: NSSize(width: max(width - inset.width * 2, 0), height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading]
    )
    return CGSize(width: width, height: ceil(bounds.height) + inset.height * 2)
  }

  func makeCoordinator() -> Coordinator {
    Coordinator()
  }

  // MARK: - Coordinator

  final class Coordinator: NSObject, NSTextViewDelegate {
    var onSelectionChanged: ((String?) -> Void)?
    var onAskChatGPT: ((String) -> Void)?
    var onSplit: ((Subtitle.TextSelection) -> Void)?

    /// Previous selected text, to avoid redundant callbacks.
    private var lastSelectedText: String?

    func textViewDidChangeSelection(_ notification: Notification) {
      guard let textView = notification.object as? NSTextView else { return }
      let selectedText = Self.selectedText(in: textView.string, range: textView.selectedRange())
      if selectedText != lastSelectedText {
        lastSelectedText = selectedText
        onSelectionChanged?(selectedText)
      }
    }

    /// Prepends the subtitle actions to the right-click menu.
    ///
    /// AppKit selections are not snapped while dragging, so the actions snap
    /// the selection to whole words when they run, like iOS does on select.
    func textView(
      _ view: NSTextView,
      menu: NSMenu,
      for event: NSEvent,
      at charIndex: Int
    ) -> NSMenu? {
      let text = view.string
      let range = WordBoundary.snapToWordBoundaries(in: text, range: view.selectedRange())
      guard let selectedText = Self.selectedText(in: text, range: range) else {
        return menu
      }

      var items: [NSMenuItem] = []

      if SelectableSubtitleTextView.canSplit(text: text, at: range) {
        let selection = Subtitle.TextSelection(
          utf16Range: range.location..<(range.location + range.length)
        )
        items.append(
          .action(
            title: SelectableSubtitleTextView.splitActionTitle,
            systemImage: "scissors"
          ) { [weak self] in
            self?.onSplit?(selection)
          }
        )
      }

      items.append(
        .action(title: "Ask ChatGPT", systemImage: "sparkle.magnifyingglass") { [weak self] in
          self?.onAskChatGPT?(selectedText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
      )
      items.append(.separator())

      for (index, item) in items.enumerated() {
        menu.insertItem(item, at: index)
      }
      Self.removeEditingItems(from: menu)
      return menu
    }

    /// Editing commands, and submenus built from them, that AppKit adds to
    /// every text view's menu but that a read-only subtitle cannot perform.
    private static let editingActions: Set<Selector> = [
      #selector(NSText.cut(_:)),
      #selector(NSText.paste(_:)),
      #selector(NSTextView.pasteAsPlainText(_:)),
      #selector(NSText.delete(_:)),
      #selector(NSFontManager.orderFrontFontPanel(_:)),
      #selector(NSText.showGuessPanel(_:)),
      #selector(NSText.checkSpelling(_:)),
      #selector(NSTextView.orderFrontSubstitutionsPanel(_:)),
    ]

    private static func removeEditingItems(from menu: NSMenu) {
      for item in menu.items where isEditingItem(item) {
        menu.removeItem(item)
      }
      // Drop separators left leading, trailing, or doubled by the removals.
      var previousWasSeparator = true
      for item in menu.items {
        if item.isSeparatorItem, previousWasSeparator {
          menu.removeItem(item)
        } else {
          previousWasSeparator = item.isSeparatorItem
        }
      }
      if let last = menu.items.last, last.isSeparatorItem {
        menu.removeItem(last)
      }
    }

    private static func isEditingItem(_ item: NSMenuItem) -> Bool {
      if let action = item.action, editingActions.contains(action) {
        return true
      }
      return item.submenu?.items.contains(where: isEditingItem) ?? false
    }

    private static func selectedText(in text: String, range: NSRange) -> String? {
      guard range.length > 0, let swiftRange = Range(range, in: text) else { return nil }
      let extracted = String(text[swiftRange])
      return extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : extracted
    }
  }
}

/// A read-only subtitle text view that lets playback keys through.
///
/// After a selection the text view stays first responder and would swallow
/// unmodified Space and Left/Right Arrow, so the Playback menu's Play/Pause
/// and Skip shortcuts stopped working. With Shift, arrows still extend the
/// selection.
private final class SubtitleNSTextView: NSTextView {
  private static let playbackKeyCodes: Set<UInt16> = [
    49,  // Space
    123,  // Left Arrow
    124,  // Right Arrow
  ]

  override func keyDown(with event: NSEvent) {
    // Arrow keys always carry the function and numeric-pad flags.
    let modifiers = event.modifierFlags
      .intersection(.deviceIndependentFlagsMask)
      .subtracting([.function, .numericPad])
    if modifiers.isEmpty, Self.playbackKeyCodes.contains(event.keyCode) {
      nextResponder?.keyDown(with: event)
      return
    }
    super.keyDown(with: event)
  }
}

/// Runs a menu item's closure. `NSMenuItem.target` is weak, so the item keeps
/// its handler alive through `representedObject`.
private final class MenuItemHandler: NSObject {
  private let handler: () -> Void

  init(handler: @escaping () -> Void) {
    self.handler = handler
  }

  @objc func invoke() {
    handler()
  }
}

extension NSMenuItem {
  /// Creates a menu item that runs `handler` when chosen.
  fileprivate static func action(
    title: String,
    systemImage: String,
    handler: @escaping () -> Void
  ) -> NSMenuItem {
    let menuItemHandler = MenuItemHandler(handler: handler)
    let item = NSMenuItem(
      title: title,
      action: #selector(MenuItemHandler.invoke),
      keyEquivalent: ""
    )
    item.target = menuItemHandler
    item.representedObject = menuItemHandler
    item.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: nil)
    return item
  }
}
#endif


// MARK: - WordBoundary

/// Pure utility for word boundary calculations using NLTokenizer.
///
/// Thread Safety: Each method creates its own NLTokenizer instance locally,
/// making all operations thread-safe. Apple's documentation notes that
/// NLTokenizer instances should not be shared across threads, but since
/// we create a fresh instance per call with no shared state, this is safe
/// for concurrent use from any thread or dispatch queue.
enum WordBoundary {
  /// Snaps an NSRange to word boundaries within the given text.
  /// Uses NLTokenizer for intelligent word detection with language awareness.
  /// - Parameters:
  ///   - text: The text containing the selection
  ///   - range: The current selection range
  /// - Returns: A new NSRange adjusted to word boundaries
  /// - Note: Creates a local NLTokenizer instance per call (thread-safe).
  static func snapToWordBoundaries(in text: String, range: NSRange) -> NSRange {
    guard range.length > 0,
          let swiftRange = Range(range, in: text) else { return range }

    let tokenizer = NLTokenizer(unit: .word)
    tokenizer.string = text

    // Find word containing selection start
    let startTokenRange = tokenizer.tokenRange(at: swiftRange.lowerBound)

    // Find word containing selection end (use index before upperBound to get the last word)
    let endIndex = swiftRange.upperBound > text.startIndex
      ? text.index(before: swiftRange.upperBound)
      : swiftRange.upperBound
    let endTokenRange = tokenizer.tokenRange(at: endIndex)

    // If either token range is empty, fall back to original range
    guard !startTokenRange.isEmpty, !endTokenRange.isEmpty else { return range }

    let newStart = startTokenRange.lowerBound
    let newEnd = endTokenRange.upperBound

    return NSRange(newStart..<newEnd, in: text)
  }
}

// MARK: - Preview

#Preview {
  VStack(spacing: 20) {
    SelectableSubtitleTextView(
      content: .plainText(text: "Hello world, this is a test sentence.", startTime: 0, endTime: 5)
    )
    .padding()
    .background(.quaternary)
    .clipShape(RoundedRectangle(cornerRadius: 12))
  }
  .padding()
}
