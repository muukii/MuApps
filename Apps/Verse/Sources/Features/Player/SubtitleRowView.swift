import VerseLibrary
//
//  SubtitleRowView.swift
//  YouTubeSubtitle
//
//  Created by Claude on 2025/12/19.
//

import CoreMedia
import SwiftUI

#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Subtitle Row View

struct SubtitleRowView: View {

  enum Style {
    case row
    case inline
  }

  enum PlaybackPhase {

    case upcoming
    case active
    case past

    init(cue: Subtitle.Cue, currentCueStartTime: Double?) {
      guard let currentCueStartTime, cue.startTime <= currentCueStartTime else {
        self = .upcoming
        return
      }
      if cue.endTime <= currentCueStartTime {
        self = .past
      } else {
        self = .active
      }
    }

    func playbackTime(at currentTime: CurrentTime) -> Double {
      switch self {
      case .upcoming:
        -.infinity
      case .active:
        currentTime.value
      case .past:
        .infinity
      }
    }

  }

  struct Focus: Hashable {

    let cueID: Subtitle.Cue.ID
    let range: NSRange

  }

  enum Action {
    case tap
    case setRepeatA
    case setRepeatB
    case setRepeatRange
    case askChatGPT
    case translate
    case askChatGPTSelection(String)
    case toggleBookmark
    case mergeWithPrevious
    case mergeWithNext
    case split(Subtitle.TextSelection)
    case pauseTracking
    case focus(Focus)
  }

  let cue: Subtitle.Cue
  /// Only active cues, including overlapping cues, observe playback ticks.
  let currentTime: CurrentTime
  let isCurrent: Bool
  let isBookmarked: Bool
  let canMergeWithPrevious: Bool
  let canMergeWithNext: Bool
  var style: Style = .row
  var playbackPhase: PlaybackPhase = .active
  var isTrackingEnabled: Bool = true
  let onAction: (Action) -> Void

  /// Computed highlight time - only reads currentTime.value when this row is current
  private var highlightTime: CMTime? {
    guard isCurrent else { return nil }
    return CMTime(seconds: currentTime.value, preferredTimescale: 600)
  }

  var body: some View {
    Group {
      switch style {
      case .row:
        row
      case .inline:
        inline
      }
    }
    .animation(.snappy, value: isCurrent)
    .foregroundStyle(.tint)
  }

  private var inline: some View {
    HStack(spacing: 8) {
      subtitleText

      if isBookmarked {
        Image(systemName: "bookmark.fill")
          .font(.caption)
          .accessibilityLabel("Bookmarked")
      }

      menu
    }
    .fixedSize()
    .accessibilityIdentifier("subtitleInline-\(cue.id)")
  }

  private var row: some View {
    VStack(spacing: 4) {

      HStack(alignment: .top, spacing: 8) {
        
        Button {
          onAction(.tap)
        } label: {
          RoundedRectangle(cornerRadius: 8)
            .frame(minHeight: 0)
            .frame(width: 30)
            .foregroundStyle(.quinary)
            .overlay(alignment: .top) {
              if isBookmarked {
                Image(systemName: "bookmark.fill")
                  .font(.system(size: 10))
                  .foregroundStyle(.tint)
                  .padding(.top, 6)
              }
            }
        }
        .buttonStyle(.plain)

        subtitleText

        menu
      }
      .padding(.bottom, 10)
      .padding(.horizontal, 8)
    }
  }

  private var subtitleText: some View {
    let isSingleLine: Bool = switch style {
    case .row: false
    case .inline: true
    }

    let textView = SelectableSubtitleTextView(
      content: .init(
        text: cue.decodedText,
        wordTimings: cue.wordTimings,
        startTime: cue.startTime,
        endTime: cue.endTime
      ),
      highlightTime: highlightTime,
      font: .systemFont(ofSize: 18, weight: isSingleLine ? .regular : .bold, width: .standard),
      textColor: .appAccent,
      playedTextColor: .appAccent,
      unplayedTextColor: .appAccent.withAlphaComponent(0.4),
      lineSpacing: 10,
      isSingleLine: isSingleLine,
      playbackTime: playbackPhase.playbackTime(at: currentTime),
      onSelectionChanged: { selection in
        if selection != nil {
          onAction(.pauseTracking)
        }
      },
      onAskChatGPT: { selectedText in
        onAction(.askChatGPTSelection(selectedText))
      },
      onSplit: { selection in
        onAction(.split(selection))
      }
    )

    let focus = textView.highlightedRange.map { Focus(cueID: cue.id, range: $0) }

    return textView
      .overlay(alignment: .topLeading) {
        if isSingleLine, let focus {
          let rect = textView.highlightFrame(for: focus.range)
          // Scroll targets need layout positions, not rendering offsets.
          HStack(spacing: 0) {
            Color.clear.frame(width: rect.minX)
            Color.clear
              .frame(width: rect.width)
              .id(focus)
          }
          .frame(height: rect.height)
          .padding(.top, rect.minY)
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        }
      }
      .onChange(of: isSingleLine && isTrackingEnabled ? focus : nil, initial: true) { _, focus in
        guard let focus else { return }
        onAction(.focus(focus))
      }
      .fixedSize(horizontal: isSingleLine, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var menu: some View {
    // Menu button for actions
    Menu {
      switch style {
      case .row:
        EmptyView()
      case .inline:
        Button {
          onAction(.tap)
        } label: {
          Label("Play from \(formatTime(cue.startTime))", systemImage: "play.fill")
        }

        Divider()
      }

      Button {
        onAction(.toggleBookmark)
      } label: {
        Label(
          isBookmarked ? "Remove Bookmark" : "Bookmark",
          systemImage: isBookmarked ? "bookmark.slash" : "bookmark"
        )
      }

      Button {
        #if os(iOS)
          UIPasteboard.general.string = cue.decodedText
        #else
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(cue.decodedText, forType: .string)
        #endif
      } label: {
        Label("Copy", systemImage: "doc.on.doc")
      }

      Button {
        onAction(.askChatGPT)
      } label: {
        Label("Ask ChatGPT", systemImage: "sparkle.magnifyingglass")
      }

      Button {
        onAction(.translate)
      } label: {
        Label("Translate", systemImage: "character.book.closed")
      }

      Divider()

      Button {
        onAction(.setRepeatRange)
      } label: {
        Label("Repeat This", systemImage: "repeat.1")
      }

      Button {
        onAction(.setRepeatA)
      } label: {
        Label("Set as A (Start)", systemImage: "a.circle")
      }

      Button {
        onAction(.setRepeatB)
      } label: {
        Label("Set as B (End)", systemImage: "b.circle")
      }

      Section("Edit Chunk") {
        Button {
          onAction(.mergeWithPrevious)
        } label: {
          Label("Merge with Previous", systemImage: "arrow.up")
        }
        .disabled(!canMergeWithPrevious)

        Button {
          onAction(.mergeWithNext)
        } label: {
          Label("Merge with Next", systemImage: "arrow.down")
        }
        .disabled(!canMergeWithNext)
      }
    } label: {
      Image(systemName: "ellipsis")
        .font(.system(size: 18))
        .foregroundStyle(.primary)
        .frame(width: 32, height: 24)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  private func formatTime(_ seconds: Double) -> String {
    let totalSeconds = Int(seconds)
    let hours = totalSeconds / 3600
    let minutes = (totalSeconds % 3600) / 60
    let secs = totalSeconds % 60
    let millis = Int((seconds.truncatingRemainder(dividingBy: 1)) * 1000)

    if hours > 0 {
      return String(format: "%d:%02d:%02d.%03d", hours, minutes, secs, millis)
    } else {
      return String(format: "%d:%02d.%03d", minutes, secs, millis)
    }
  }
}

// MARK: - Preview

#Preview("SubtitleRowView") {
  struct PreviewWrapper: View {
    let currentTime: CurrentTime = {
      let time = CurrentTime()
      time.value = 66
      return time
    }()

    var body: some View {
      VStack {
        SubtitleRowView(
          cue: Subtitle.Cue(
            id: 1,
            startTime: 65.5,
            endTime: 68.2,
            text: "This is the currently playing subtitle with some longer text to see how it wraps.",
            wordTimings: nil
          ),
          currentTime: currentTime,
          isCurrent: true,
          isBookmarked: true,
          canMergeWithPrevious: false,
          canMergeWithNext: true,
          onAction: { _ in }
        )
        .padding()

        SubtitleRowView(
          cue: Subtitle.Cue(
            id: 2,
            startTime: 125.75,
            endTime: 129.0,
            text: "A subtitle that is not currently active.",
            wordTimings: nil
          ),
          currentTime: currentTime,
          isCurrent: false,
          isBookmarked: false,
          canMergeWithPrevious: true,
          canMergeWithNext: false,
          onAction: { _ in }
        )
        .padding()
      }
    }
  }
  return PreviewWrapper()
}

#Preview("Word Highlight") {
  struct PreviewWrapper: View {
    // Set currentTime to highlight "beautiful" (starts at 10.8)
    let currentTime: CurrentTime = {
      let time = CurrentTime()
      time.value = 10.9  // During "beautiful"
      return time
    }()

    var body: some View {
      VStack(spacing: 20) {
        Text("Word \"beautiful\" should be highlighted")
          .font(.caption)
          .foregroundStyle(.secondary)

        SubtitleRowView(
          cue: Subtitle.Cue(
            id: 1,
            startTime: 10.0,
            endTime: 13.5,
            text: "This is a beautiful example of word highlighting.",
            wordTimings: [
              Subtitle.WordTiming(text: "This", startTime: 10.0, endTime: 10.2),
              Subtitle.WordTiming(text: "is", startTime: 10.2, endTime: 10.4),
              Subtitle.WordTiming(text: "a", startTime: 10.4, endTime: 10.5),
              Subtitle.WordTiming(text: "beautiful", startTime: 10.8, endTime: 11.2),
              Subtitle.WordTiming(text: "example", startTime: 11.3, endTime: 11.7),
              Subtitle.WordTiming(text: "of", startTime: 11.8, endTime: 11.9),
              Subtitle.WordTiming(text: "word", startTime: 12.0, endTime: 12.3),
              Subtitle.WordTiming(text: "highlighting.", startTime: 12.4, endTime: 13.0),
            ]
          ),
          currentTime: currentTime,
          isCurrent: true,
          isBookmarked: false,
          canMergeWithPrevious: false,
          canMergeWithNext: false,
          onAction: { action in
            print("Action: \(action)")
          }
        )
        .padding()
        .tint(.blue)
      }
    }
  }
  return PreviewWrapper()
}
