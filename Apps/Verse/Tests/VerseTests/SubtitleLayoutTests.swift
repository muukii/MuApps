#if os(iOS)
import CoreMedia
import SwiftUI
import Testing
import UIKit
import VerseLibrary
import os

@testable import Verse

@Suite("Subtitle reader layouts", .serialized)
@MainActor
struct SubtitleLayoutTests {

  @Test(arguments: [
    CGSize(width: 320, height: 480),
    CGSize(width: 390, height: 180),
    CGSize(width: 960, height: 480),
  ])
  func horizontalTextStaysOnOneLineWithoutNestedScrolling(size: CGSize) async throws {
    let window = try host(layout: .horizontal, size: size)
    defer { window.isHidden = true }
    try await settle(window)
    #expect(window.bounds.size == size)

    let horizontal = try #require(scrollViews(in: window).first {
      $0.isScrollEnabled && $0.contentSize.width > $0.bounds.width + 1
    })
    let textViews = scrollViews(in: horizontal).compactMap { $0 as? UITextView }
    #expect(textViews.count >= 2)
    #expect(textViews.contains { $0.bounds.width > size.width })
    #expect(textViews.contains { $0.bounds.width < size.width })
    #expect(!scrollViews(in: horizontal).contains { $0 !== horizontal && $0.isScrollEnabled })
    #expect(horizontal.contentSize.height <= horizontal.bounds.height + 1)

    let firstLine = try #require(textViews.first).convert(.zero, to: window).y
    for textView in textViews {
      #expect(textView.textContainer.maximumNumberOfLines == 1)
      #expect(!textView.text.unicodeScalars.contains { CharacterSet.newlines.contains($0) })
      #expect(abs(textView.convert(.zero, to: window).y - firstLine) < 1)
      #expect(textView.bounds.height < 40)

      var lineCount = 0
      let glyphs = NSRange(location: 0, length: textView.layoutManager.numberOfGlyphs)
      textView.layoutManager.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, _, _ in
        lineCount += 1
      }
      #expect(lineCount == 1)
      #expect(textView.layoutManager.glyphRange(for: textView.textContainer) == glyphs)
    }

    let multiline = try #require(textViews.first { $0.text.hasPrefix("Cue 2:") })
    #expect(multiline.text == longSubtitle.components(separatedBy: .newlines).joined(separator: " "))
    #expect(multiline.text.utf16.count == longSubtitle.utf16.count)
  }

  @Test
  func horizontalReaderCanReachTheEndOfALongCue() async throws {
    let window = try host(layout: .horizontal, size: .init(width: 390, height: 180))
    defer { window.isHidden = true }
    try await settle(window)

    let horizontal = try #require(scrollViews(in: window).first {
      $0.isScrollEnabled && $0.contentSize.width > $0.bounds.width + 1
    })
    let textView = try #require(scrollViews(in: horizontal).compactMap { $0 as? UITextView }.first {
      $0.text.hasPrefix("Cue 2:")
    })
    let textFrame = textView.convert(textView.bounds, to: horizontal)
    horizontal.setContentOffset(
      .init(x: textFrame.maxX - horizontal.bounds.width + 16, y: 0), animated: false
    )
    try await settle(window)

    let lastGlyph = NSRange(location: textView.layoutManager.numberOfGlyphs - 1, length: 1)
    let lastCharacter = textView.layoutManager.boundingRect(forGlyphRange: lastGlyph, in: textView.textContainer)
      .offsetBy(dx: textView.textContainerInset.left, dy: textView.textContainerInset.top)
    #expect(horizontal.convert(horizontal.bounds, to: window).contains(textView.convert(lastCharacter, to: window)))
  }

  @Test
  func horizontalReaderKeepsGeometryStableWhileScrollingPastLongCues() async throws {
    var isTrackingEnabled = true
    let cues = (1...8).map { index in
      Subtitle.Cue(
        id: index,
        startTime: Double(index * 10),
        endTime: Double((index + 1) * 10),
        text: index == 4
          ? "Long subtitle: " + String(repeating: "Keep reading the same uninterrupted line. ", count: 16) + "END"
          : "Cue \(index): " + String(repeating: "Short text. ", count: index),
        wordTimings: nil
      )
    }
    let window = try host(
      layout: .horizontal,
      size: .init(width: 390, height: 180),
      cues: cues,
      currentCueID: 4,
      isTrackingEnabled: .init(
        get: { isTrackingEnabled },
        set: { isTrackingEnabled = $0 }
      )
    )
    defer { window.isHidden = true }
    try await settle(window)
    isTrackingEnabled = false

    let horizontal = try #require(scrollViews(in: window).first {
      $0.isScrollEnabled && $0.contentSize.width > $0.bounds.width + 1
    })
    let initialWidth = horizontal.contentSize.width
    let initialOffset = horizontal.contentOffset.x
    let endOffset = initialWidth - horizontal.bounds.width + horizontal.adjustedContentInset.right

    for target in stride(from: initialOffset, through: endOffset, by: 150) {
      horizontal.setContentOffset(.init(x: target, y: 0), animated: false)
      window.layoutIfNeeded()
      try await Task.sleep(for: .milliseconds(50))
      window.layoutIfNeeded()
      try #require(abs(horizontal.contentSize.width - initialWidth) < 1)
      try #require(abs(horizontal.contentOffset.x - target) < 1)
    }
    #expect(!isTrackingEnabled)
  }

  @Test
  func verticalListStillScrollsVertically() async throws {
    let window = try host(layout: .vertical, size: .init(width: 390, height: 300))
    defer { window.isHidden = true }
    try await settle(window)

    let readers = scrollViews(in: window).filter(\.isScrollEnabled)
    #expect(readers.contains { $0.contentSize.height > $0.bounds.height + 1 })
    #expect(!readers.contains { $0.contentSize.width > $0.bounds.width + 1 })
  }

  @Test
  func horizontalReaderInitiallyFollowsCurrentCue() async throws {
    let window = try host(
      layout: .horizontal,
      size: .init(width: 390, height: 480),
      currentCueID: 6
    )
    defer { window.isHidden = true }
    try await settle(window)

    let horizontal = try #require(scrollViews(in: window).first {
      $0.isScrollEnabled && $0.contentSize.width > $0.bounds.width + 1
    })
    #expect(horizontal.contentOffset.x > horizontal.bounds.width)
    let currentText = try #require(scrollViews(in: horizontal).compactMap { $0 as? UITextView }.first {
      $0.text.hasPrefix("Cue 6:")
    })
    expectBoldHighlight(NSRange(location: 0, length: currentText.attributedText.length), in: currentText)
    let leading = currentText.convert(.zero, to: window).x
    #expect(leading >= 0)
    #expect(leading < 40)
  }

  @Test
  func horizontalReaderDoesNotFollowWhenTrackingIsOff() async throws {
    let window = try host(
      layout: .horizontal,
      size: .init(width: 390, height: 480),
      currentCueID: 6,
      isTrackingEnabled: .constant(false)
    )
    defer { window.isHidden = true }
    try await settle(window)

    let horizontal = try #require(scrollViews(in: window).first {
      $0.isScrollEnabled && $0.contentSize.width > $0.bounds.width + 1
    })
    #expect(horizontal.contentOffset.x <= 0)
  }

  @Test(arguments: [SubtitleListView.Layout.vertical, .horizontal])
  func selectingTextPausesTracking(layout: SubtitleListView.Layout) async throws {
    var isTrackingEnabled = true
    let window = try host(
      layout: layout,
      size: .init(width: 390, height: 480),
      isTrackingEnabled: .init(
        get: { isTrackingEnabled },
        set: { isTrackingEnabled = $0 }
      )
    )
    defer { window.isHidden = true }
    try await settle(window)

    let textView = try #require(scrollViews(in: window).compactMap { $0 as? UITextView }.first)
    #expect(isTrackingEnabled)
    textView.selectedRange = .init(location: 0, length: 1)
    textView.delegate?.textViewDidChangeSelection?(textView)
    #expect(!isTrackingEnabled)
  }

  @Test
  func horizontalReaderFollowsWordsInsideTheSameCueAndResumesAtTheHighlight() async throws {
    let time = CurrentTime()
    time.value = 0.2
    let tracking = TrackingState()
    let words = (0..<40).map { index in
      Subtitle.WordTiming(text: "word\(index)", startTime: Double(index), endTime: Double(index) + 0.8)
    }
    let cue = Subtitle.Cue(id: 1, startTime: 0, endTime: 40, text: words.map(\.text).joined(separator: " "), wordTimings: words)
    let window = try host(
      layout: .horizontal,
      size: .init(width: 390, height: 180),
      cues: [cue],
      currentCueID: 1,
      currentTime: time,
      isTrackingEnabled: .init(get: { tracking.isEnabled }, set: { tracking.isEnabled = $0 })
    )
    defer { window.isHidden = true }
    try await settle(window)

    let horizontal = try #require(scrollViews(in: window).first {
      $0.isScrollEnabled && $0.contentSize.width > $0.bounds.width + 1
    })
    let textView = try #require(scrollViews(in: horizontal).compactMap { $0 as? UITextView }.first)
    let initialWidth = horizontal.contentSize.width
    time.value = 20.2
    try await settle(window)
    #expect(horizontal.contentOffset.x > 500)
    try expectHighlight("word20", in: textView, visibleIn: horizontal)

    tracking.isEnabled = false
    try await settle(window)
    let stoppedOffset = horizontal.contentOffset.x
    time.value = 25.2
    try await settle(window)
    #expect(abs(horizontal.contentOffset.x - stoppedOffset) < 1)

    tracking.isEnabled = true
    try await settle(window)
    #expect(horizontal.contentOffset.x > stoppedOffset + 50)
    try expectHighlight("word25", in: textView, visibleIn: horizontal)
    #expect(abs(horizontal.contentSize.width - initialWidth) < 1)
  }

  @Test
  func timedHighlightGapDoesNotScrollOrBoldTheCue() async throws {
    let time = CurrentTime()
    time.value = 20.2
    let words = (0..<40).map { index in
      Subtitle.WordTiming(text: "word\(index)", startTime: Double(index), endTime: Double(index) + 0.5)
    }
    let cue = Subtitle.Cue(id: 1, startTime: 0, endTime: 40, text: words.map(\.text).joined(separator: " "), wordTimings: words)
    let window = try host(layout: .horizontal, size: .init(width: 390, height: 180), cues: [cue], currentCueID: 1, currentTime: time)
    defer { window.isHidden = true }
    try await settle(window)
    let horizontal = try #require(scrollViews(in: window).first {
      $0.isScrollEnabled && $0.contentSize.width > $0.bounds.width + 1
    })
    let textView = try #require(scrollViews(in: horizontal).compactMap { $0 as? UITextView }.first)
    let offset = horizontal.contentOffset.x
    let width = horizontal.contentSize.width
    time.value = 20.7
    try await settle(window)
    #expect(abs(horizontal.contentOffset.x - offset) < 1)
    #expect(abs(horizontal.contentSize.width - width) < 1)
    expectBoldHighlight(nil, in: textView)
  }

  @Test
  func selectionSurvivesWordHighlightUpdatesWithoutResumingFollow() async throws {
    let time = CurrentTime()
    time.value = 10.2
    let tracking = TrackingState()
    let words = (0..<30).map { index in
      Subtitle.WordTiming(text: "word\(index)", startTime: Double(index), endTime: Double(index) + 0.8)
    }
    let cue = Subtitle.Cue(id: 1, startTime: 0, endTime: 30, text: words.map(\.text).joined(separator: " "), wordTimings: words)
    let window = try host(
      layout: .horizontal,
      size: .init(width: 390, height: 180),
      cues: [cue],
      currentCueID: 1,
      currentTime: time,
      isTrackingEnabled: .init(get: { tracking.isEnabled }, set: { tracking.isEnabled = $0 })
    )
    defer { window.isHidden = true }
    try await settle(window)
    let textView = try #require(scrollViews(in: window).compactMap { $0 as? UITextView }.first)
    let selection = (textView.text as NSString).range(of: "word10")
    textView.selectedRange = selection
    textView.delegate?.textViewDidChangeSelection?(textView)
    try await settle(window)
    #expect(!tracking.isEnabled)
    time.value = 11.2
    try await settle(window)
    #expect(textView.selectedRange == selection)
    textView.selectedRange = NSRange(location: 0, length: 0)
    textView.delegate?.textViewDidChangeSelection?(textView)
    #expect(!tracking.isEnabled)
  }

  @Test
  func focusRangeUsesTheHighlightTimingAndUTF16Offsets() {
    let timings = [
      Subtitle.WordTiming(text: "🦊", startTime: 10, endTime: 11),
      Subtitle.WordTiming(text: "café", startTime: 12, endTime: 13),
    ]
    let cases: [(Double, NSRange?)] = [
      (9.9, nil), (10, NSRange(location: 0, length: 2)), (11, nil),
      (12, NSRange(location: 3, length: 4)), (13, nil),
    ]
    for (time, expected) in cases {
      let view = SelectableSubtitleTextView(content: .timedWords(timings), highlightTime: CMTime(seconds: time, preferredTimescale: 600))
      #expect(view.highlightedRange == expected)
    }
    let inactive = SelectableSubtitleTextView(content: .timedWords(timings))
    #expect(inactive.highlightedRange == nil)
    let plain = SelectableSubtitleTextView(content: .plainText(text: "🦊 café", startTime: 10, endTime: 13), highlightTime: CMTime(seconds: 12, preferredTimescale: 600))
    #expect(plain.highlightedRange == NSRange(location: 0, length: 7))
  }

  @Test(arguments: ["🦊 café", "مرحبا"])
  func focusFrameMatchesNativeGlyphLayout(word: String) async throws {
    let time = CurrentTime()
    time.value = 2.2
    let words = [
      Subtitle.WordTiming(text: String(repeating: "prefix ", count: 20), startTime: 0, endTime: 1),
      Subtitle.WordTiming(text: word, startTime: 2, endTime: 3),
      Subtitle.WordTiming(text: String(repeating: "context ", count: 20), startTime: 4, endTime: 5),
    ]
    let cue = Subtitle.Cue(id: 1, startTime: 0, endTime: 5, text: words.map(\.text).joined(separator: " "), wordTimings: words)
    let window = try host(layout: .horizontal, size: .init(width: 390, height: 180), cues: [cue], currentCueID: 1, currentTime: time)
    defer { window.isHidden = true }
    try await settle(window)
    let horizontal = try #require(scrollViews(in: window).first {
      $0.isScrollEnabled && $0.contentSize.width > $0.bounds.width + 1
    })
    let textView = try #require(scrollViews(in: horizontal).compactMap { $0 as? UITextView }.first)
    try expectHighlight(word, in: textView, visibleIn: horizontal)
  }

  @Test
  func switchingLayoutsFollowsTheCurrentHighlightOnlyWhenEnabled() async throws {
    let time = CurrentTime()
    time.value = 20.2
    let tracking = TrackingState()
    tracking.layout = .vertical
    let words = (0..<40).map { index in
      Subtitle.WordTiming(text: "word\(index)", startTime: Double(index), endTime: Double(index) + 0.8)
    }
    let cue = Subtitle.Cue(id: 1, startTime: 0, endTime: 40, text: words.map(\.text).joined(separator: " "), wordTimings: words)
    let window = try host(
      layout: .vertical,
      size: .init(width: 390, height: 180),
      cues: [cue],
      currentCueID: 1,
      currentTime: time,
      isTrackingEnabled: .init(get: { tracking.isEnabled }, set: { tracking.isEnabled = $0 }),
      layoutSelection: .init(get: { tracking.layout }, set: { tracking.layout = $0 })
    )
    defer { window.isHidden = true }
    try await settle(window)
    tracking.layout = .horizontal
    try await settle(window)
    let horizontal = try #require(scrollViews(in: window).first {
      $0.isScrollEnabled && $0.contentSize.width > $0.bounds.width + 1
    })
    let textView = try #require(scrollViews(in: horizontal).compactMap { $0 as? UITextView }.first)
    try expectHighlight("word20", in: textView, visibleIn: horizontal)

    tracking.isEnabled = false
    tracking.layout = .vertical
    try await settle(window)
    time.value = 25.2
    tracking.layout = .horizontal
    try await settle(window)
    let unfollowed = try #require(scrollViews(in: window).first {
      $0.isScrollEnabled && $0.contentSize.width > $0.bounds.width + 1
    })
    #expect(unfollowed.contentOffset.x <= 0)
    #expect(!tracking.isEnabled)
  }

  @Test
  func onlyActiveAndOverlappingCuesObservePlaybackTicks() {
    let cue = Subtitle.Cue(id: 1, startTime: 10, endTime: 20, text: "A timed cue", wordTimings: nil)
    let cases: [(start: Double?, expected: Double?, changeCount: Int)] = [
      (nil, -.infinity, 0),
      (0, -.infinity, 0),
      (10, nil, 1),
      (15, nil, 1),
      (20, .infinity, 0),
      (30, .infinity, 0),
    ]
    for testCase in cases {
      let time = CurrentTime()
      time.value = (testCase.start ?? 0) + 0.2
      let phase = SubtitleRowView.PlaybackPhase(cue: cue, currentCueStartTime: testCase.start)
      let changes = OSAllocatedUnfairLock(initialState: 0)
      let value = withObservationTracking {
        phase.playbackTime(at: time)
      } onChange: {
        changes.withLock { $0 += 1 }
      }
      #expect(value == (testCase.expected ?? time.value))
      time.value += 0.1
      #expect(changes.withLock { $0 } == testCase.changeCount)
    }
  }

  private func expectHighlight(_ word: String, in textView: UITextView, visibleIn horizontal: UIScrollView) throws {
    let range = (textView.text as NSString).range(of: word)
    try #require(range.location != NSNotFound)
    expectBoldHighlight(range, in: textView)
    let glyphs = textView.layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
    let rect = textView.layoutManager.boundingRect(forGlyphRange: glyphs, in: textView.textContainer)
      .offsetBy(dx: textView.textContainerInset.left, dy: textView.textContainerInset.top)
    let visible = textView.convert(rect, to: horizontal)
    let viewport = horizontal.bounds
    #expect(visible.minX >= viewport.minX)
    #expect(visible.minX < viewport.minX + 40)
    #expect(visible.maxX <= viewport.maxX)
  }

  private func expectBoldHighlight(_ expectedRange: NSRange?, in textView: UITextView) {
    let text: NSAttributedString = textView.attributedText
    let fullRange = NSRange(location: 0, length: text.length)
    var boldRanges: [NSRange] = []
    text.enumerateAttribute(.strokeWidth, in: fullRange) { value, range, _ in
      if let width = value as? Double {
        #expect(width < 0)
        boldRanges.append(range)
      }
    }
    #expect(boldRanges == (expectedRange.map { [$0] } ?? []))
    text.enumerateAttribute(.underlineStyle, in: fullRange) { value, _, _ in
      #expect(value == nil)
    }
  }

  @Observable
  fileprivate final class TrackingState {

    var isEnabled = true
    var layout = SubtitleListView.Layout.horizontal

  }

  private func host(
    layout: SubtitleListView.Layout,
    size: CGSize,
    cues: [Subtitle.Cue]? = nil,
    currentCueID: Subtitle.Cue.ID? = nil,
    currentTime: CurrentTime = CurrentTime(),
    isTrackingEnabled: Binding<Bool> = .constant(true),
    layoutSelection: Binding<SubtitleListView.Layout>? = nil
  ) throws -> UIWindow {
    let cues: [Subtitle.Cue] = cues ?? (1...8).map { index in
      let text = index == 2 ? longSubtitle : "Cue \(index): " + String(repeating: "A subtitle to read. ", count: index)
      return Subtitle.Cue(
        id: index,
        startTime: Double(index * 100),
        endTime: Double(index * 100) + Double(index),
        text: text,
        wordTimings: nil
      )
    }
    let controller = UIHostingController(
      rootView: SubtitleListView(
        cues: cues,
        currentTime: currentTime,
        currentCueID: currentCueID,
        isLoading: false,
        error: nil,
        bookmarkedCueIDs: [2],
        layout: layoutSelection ?? .constant(layout),
        isTrackingEnabled: isTrackingEnabled,
        onAction: { _ in }
      )
      .ignoresSafeArea()
    )
    let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    let window = UIWindow(windowScene: scene)
    window.frame = .init(origin: .zero, size: size)
    window.rootViewController = controller
    window.isHidden = false
    return window
  }

  private var longSubtitle: String {
    "Cue 2: A subtitle\nwith explicit\r\nline breaks\u{2028}and paragraphs\u{2029}"
      + String(repeating: "Long text continues horizontally without wrapping. ", count: 40)
      + "SUNFLOWER"
  }

  private func settle(_ window: UIWindow) async throws {
    window.layoutIfNeeded()
    try await Task.sleep(for: .seconds(1))
    window.layoutIfNeeded()
  }

  private func scrollViews(in view: UIView) -> [UIScrollView] {
    let current = (view as? UIScrollView).map { [$0] } ?? []
    return current + view.subviews.flatMap { scrollViews(in: $0) }
  }

}
#endif
