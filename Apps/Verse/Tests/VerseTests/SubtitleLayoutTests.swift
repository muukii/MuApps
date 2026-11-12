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
  func horizontalCardsKeepReadableWidthsAndScrollableText(size: CGSize) async throws {
    let window = host(layout: .horizontal, size: size)
    defer { window.isHidden = true }
    try await settle(window)

    let horizontal = try #require(scrollViews(in: window).first {
      $0.isScrollEnabled && $0.contentSize.width > $0.bounds.width + 1
    })
    let cardReaders = scrollViews(in: horizontal).filter {
      $0 !== horizontal && !($0 is UITextView)
    }
    #expect(!cardReaders.isEmpty)
    for reader in cardReaders {
      #expect(reader.bounds.width > 0)
      #expect(reader.bounds.width < size.width)
      #expect(reader.bounds.width <= 420)
      #expect(reader.bounds.height > 0)
      #expect(abs(reader.bounds.width - cardReaders[0].bounds.width) < 1)
    }
    #expect(cardReaders.contains { $0.contentSize.height > $0.bounds.height + 1 })
  }

  @Test
  func verticalListStillScrollsVertically() async throws {
    let window = host(layout: .vertical, size: .init(width: 390, height: 300))
    defer { window.isHidden = true }
    try await settle(window)

    let readers = scrollViews(in: window).filter(\.isScrollEnabled)
    #expect(readers.contains { $0.contentSize.height > $0.bounds.height + 1 })
    #expect(!readers.contains { $0.contentSize.width > $0.bounds.width + 1 })
  }

  @Test
  func horizontalReaderInitiallyFollowsCurrentCue() async throws {
    let window = host(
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
  }

  private func host(
    layout: SubtitleListView.Layout,
    size: CGSize,
    currentCueID: Subtitle.Cue.ID? = nil
  ) -> UIWindow {
    let cues = (1...8).map { index in
      Subtitle.Cue(
        id: index,
        startTime: Double(index * 100),
        endTime: Double(index * 100) + Double(index),
        text: String(repeating: "A long subtitle that wraps and remains readable. ", count: 40),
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
        isTrackingEnabled: .constant(true),
        onAction: { _ in }
      )
      .ignoresSafeArea()
    )
    let window = UIWindow(frame: .init(origin: .zero, size: size))
    window.rootViewController = controller
    window.isHidden = false
    return window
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
