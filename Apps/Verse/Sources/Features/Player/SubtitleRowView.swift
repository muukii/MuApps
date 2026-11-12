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
    case card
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
  }

  let cue: Subtitle.Cue
  /// Current playback time (reads .value only when isCurrent, so only this row re-renders)
  let currentTime: CurrentTime
  let isCurrent: Bool
  let isBookmarked: Bool
  let canMergeWithPrevious: Bool
  let canMergeWithNext: Bool
  var style: Style = .row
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
      case .card:
        card
      }
    }
    .animation(.snappy, value: isCurrent)
    .foregroundStyle(.tint)
  }

  private var card: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Button {
          onAction(.tap)
        } label: {
          Label(formatTime(cue.startTime), systemImage: "play.fill")
            .font(.caption.monospacedDigit())
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .background(.quinary, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play subtitle at \(formatTime(cue.startTime))")

        Spacer(minLength: 0)

        if isBookmarked {
          Image(systemName: "bookmark.fill")
            .accessibilityLabel("Bookmarked")
        }

        menu
      }

      ScrollView(.vertical) {
        subtitleText
      }
      .onScrollPhaseChange { _, phase in
        if phase == .interacting {
          onAction(.pauseTracking)
        }
      }
    }
    .padding(16)
    .frame(maxHeight: .infinity, alignment: .top)
    .background(.tint.opacity(isCurrent ? 0.12 : 0.04), in: .rect(cornerRadius: 16))
    .overlay {
      RoundedRectangle(cornerRadius: 16)
        .strokeBorder(.tint.opacity(isCurrent ? 0.6 : 0.12), lineWidth: 1)
    }
    .accessibilityIdentifier("subtitleCard-\(cue.id)")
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
    SelectableSubtitleTextView(
      content: .init(
        text: cue.decodedText,
        wordTimings: cue.wordTimings,
        startTime: cue.startTime,
        endTime: cue.endTime
      ),
      highlightTime: highlightTime,
      font: .systemFont(ofSize: 18, weight: .bold, width: .standard),
      textColor: .appAccent,
      playedTextColor: .appAccent,
      unplayedTextColor: .appAccent.withAlphaComponent(0.4),
      lineSpacing: 10,
      playbackTime: currentTime.value,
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
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var menu: some View {
    // Menu button for actions
    Menu {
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
