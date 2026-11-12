#if os(iOS)
import SwiftUI
import Testing
import UIKit
import VerseLibrary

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

  private func host(
    layout: SubtitleListView.Layout,
    size: CGSize,
    cues: [Subtitle.Cue]? = nil,
    currentCueID: Subtitle.Cue.ID? = nil,
    isTrackingEnabled: Binding<Bool> = .constant(true)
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
        currentTime: CurrentTime(),
        currentCueID: currentCueID,
        isLoading: false,
        error: nil,
        bookmarkedCueIDs: [2],
        layout: .constant(layout),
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
