import VerseLibrary
//
//  SubtitleListView.swift
//  YouTubeSubtitle
//
//  Created by Claude on 2025/12/02.
//

import CoreMedia
import ScrollEdgeEffect
import Speech
import SwiftUI
import Translation

// MARK: - Subtitle List View Container

/// Container that connects SubtitleListView to PlayerModel.
/// This isolates model observation so only this view re-renders when model.currentTime changes,
/// preventing unnecessary re-renders of the parent PlayerView.
struct SubtitleListViewContainer: View {
  @AppStorage("subtitleLayout") private var layout: SubtitleListView.Layout = .vertical

  let model: PlayerModel
  let cues: [Subtitle.Cue]
  let isLoading: Bool
  let error: String?
  let bookmarkedCueIDs: Set<Subtitle.Cue.ID>
  @Binding var isTrackingEnabled: Bool
  let onAction: (SubtitleAction) -> Void

  var body: some View {
    SubtitleListView(
      cues: cues,
      currentTime: model.currentTime,
      currentCueID: model.currentCueID,  // Use shared logic from PlayerModel
      isLoading: isLoading,
      error: error,
      bookmarkedCueIDs: bookmarkedCueIDs,
      layout: $layout,
      isTrackingEnabled: $isTrackingEnabled,
      onAction: onAction
    )
  }
}

// MARK: - Subtitle List View

struct SubtitleListView: View {

  enum Layout: String {
    case vertical
    case horizontal
  }

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  let cues: [Subtitle.Cue]
  let currentTime: CurrentTime
  let currentCueID: Subtitle.Cue.ID?
  let isLoading: Bool
  let error: String?
  /// IDs of bookmarked cues in the current transcript, used to mark rows
  let bookmarkedCueIDs: Set<Subtitle.Cue.ID>
  @Binding var layout: Layout
  /// Owned by the presenter so jumps (search, bookmarks) can re-enable tracking
  @Binding var isTrackingEnabled: Bool
  let onAction: (SubtitleAction) -> Void

  var body: some View {
    Group {
      if isLoading {
        ProgressView()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if let error {
        errorView(error: error)
      } else if cues.isEmpty {
        emptyView
      } else {
        VStack(spacing: 0) {
          HStack(spacing: 12) {
            Picker("Subtitle Layout", selection: $layout) {
              Text("List").tag(Layout.vertical)
              Text("Horizontal").tag(Layout.horizontal)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)
            .accessibilityIdentifier("subtitleLayoutPicker")

            Spacer(minLength: 0)

            trackingButton
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 8)

          subtitleList
        }
      }
    }
  }

  private var trackingButton: some View {
    Button {
      isTrackingEnabled.toggle()
    } label: {
      Label("Follow Current Subtitle", systemImage: "arrow.up.left.circle")
        .labelStyle(.iconOnly)
        .font(.system(size: 24))
        .foregroundStyle(isTrackingEnabled ? .primary : .secondary)
        .frame(width: 36, height: 36)
    }
    .buttonStyle(.glassProminent)
    .accessibilityIdentifier("subtitleTrackingButton")
    .accessibilityValue(isTrackingEnabled ? "On" : "Off")
    .help("Follow Current Subtitle")
  }

  // MARK: - Error View

  private func errorView(error: String) -> some View {
    VStack(spacing: 12) {
      Image(systemName: "exclamationmark.triangle")
        .font(.system(size: 40))
        .foregroundStyle(.orange)
      Text("Failed to load subtitles")
        .font(.headline)
      Text(error)
        .font(.caption)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
    }
    .padding()
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  // MARK: - Empty View

  private var emptyView: some View {
    ContentUnavailableView(
      "No Subtitles",
      systemImage: "text.bubble",
      description: Text("No subtitles available for this video")
    )
  }

  // MARK: - Subtitle List

  private var subtitleList: some View {
    ScrollViewReader { proxy in
      SubtitleScrollContent(
        layout: layout,
        cues: cues,
        currentTime: currentTime,
        currentCueID: currentCueID,
        bookmarkedCueIDs: bookmarkedCueIDs,
        isTrackingEnabled: isTrackingEnabled,
        onAction: onAction,
        onFocus: { focus in
          guard isTrackingEnabled else { return }
          withAnimation(reduceMotion ? nil : .smooth) {
            proxy.scrollTo(focus, anchor: .leading)
          }
        },
        onManualInteraction: {
          isTrackingEnabled = false
        }
      )
      .onScrollPhaseChange { _, newPhase in
        switch newPhase {
        case .tracking, .interacting:
          isTrackingEnabled = false
        case .idle, .decelerating, .animating:
          break
        @unknown default:
          break
        }
      }
      .onChange(of: currentCueID, initial: true) { _, newID in
        switch layout {
        case .vertical:
          guard let newID, isTrackingEnabled else {
            return
          }
          withAnimation(.bouncy) {
            proxy.scrollTo(newID, anchor: .center)
          }
        case .horizontal:
          break
        }
      }
      .onChange(of: isTrackingEnabled) { _, isEnabled in
        switch layout {
        case .vertical:
          guard isEnabled, let currentCueID else {
            return
          }
          withAnimation(.bouncy) {
            proxy.scrollTo(currentCueID, anchor: .center)
          }
        case .horizontal:
          break
        }
      }
      .id(layout)
    }
  }
}

// MARK: - Subtitle Action

enum SubtitleAction {
  case tap(time: Double)
  case setRepeatA(time: Double)
  case setRepeatB(time: Double)
  case setRepeatRange(startTime: Double, endTime: Double)
  /// Opens ChatGPT with the explanation prompt for the whole cue.
  case askChatGPT(cue: Subtitle.Cue)
  /// Opens ChatGPT with the explanation prompt for a selected part of the cue.
  case askChatGPTSelection(text: String, context: String)
  case translate(cue: Subtitle.Cue)
  /// Adds a bookmark for the cue, or removes the existing one.
  case toggleBookmark(cue: Subtitle.Cue)
  /// Merges the selected cue with one adjacent cue.
  case merge(cueID: Subtitle.Cue.ID, direction: SubtitleEditor.MergeDirection)
  /// Splits the selected cue at the start of the rendered text selection.
  case split(cueID: Subtitle.Cue.ID, selection: Subtitle.TextSelection)
}

// MARK: - Subtitle Scroll Content

/// Isolated component that re-renders when currentCueID changes.
/// Since currentCueID only changes when the subtitle changes (every few seconds),
/// this prevents re-renders every 500ms when currentTime updates.
private struct SubtitleScrollContent: View {
  let layout: SubtitleListView.Layout
  let cues: [Subtitle.Cue]
  let currentTime: CurrentTime
  let currentCueID: Subtitle.Cue.ID?
  let bookmarkedCueIDs: Set<Subtitle.Cue.ID>
  let isTrackingEnabled: Bool
  let onAction: (SubtitleAction) -> Void
  let onFocus: @MainActor @Sendable (SubtitleRowView.Focus) -> Void
  let onManualInteraction: @MainActor @Sendable () -> Void

  var body: some View {
    let currentCueStartTime = currentCueID.flatMap { id in
      cues.first { $0.id == id }?.startTime
    }
    switch layout {
    case .vertical:
      verticalList(currentCueStartTime: currentCueStartTime)
    case .horizontal:
      horizontalLine(currentCueStartTime: currentCueStartTime)
    }
  }

  private func horizontalLine(currentCueStartTime: Double?) -> some View {
    ScrollView(.horizontal) {
      // Lazy width estimates shift the scroll offset as long cues move offscreen.
      HStack(spacing: 16) {
        ForEach(cues.enumerated(), id: \.element.id) { index, cue in
          row(at: index, cue: cue, currentCueStartTime: currentCueStartTime)
            .id(cue.id)
        }
      }
      .padding(.vertical, 16)
      .frame(maxHeight: .infinity, alignment: .top)
    }
    .contentMargins(.horizontal, 16, for: .scrollContent)
    .scrollEdgeEffect(
      edges: [.leading, .trailing],
      length: SubtitleScrollEdgeMask.length,
      threshold: SubtitleScrollEdgeMask.threshold,
      animation: SubtitleScrollEdgeMask.animation
    )
    .accessibilityIdentifier("horizontalSubtitles")
  }

  private func verticalList(currentCueStartTime: Double?) -> some View {
    List {
      ForEach(cues.enumerated(), id: \.element.id) { index, cue in
        row(at: index, cue: cue, currentCueStartTime: currentCueStartTime)
          .listRowInsets(EdgeInsets(top: 3, leading: 12, bottom: 3, trailing: 12))
          .listRowSeparator(.hidden)
          .listRowBackground(Color.clear)
          .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
              onAction(.translate(cue: cue))
            } label: {
              Label("Translate", systemImage: "character.book.closed")
            }
            .tint(.blue)

            Button {
              onAction(.toggleBookmark(cue: cue))
            } label: {
              Label(
                "Bookmark",
                systemImage: bookmarkedCueIDs.contains(cue.id)
                  ? "bookmark.slash" : "bookmark"
              )
            }
            .tint(.orange)
          }
          .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button {
              onAction(.askChatGPT(cue: cue))
            } label: {
              Label("Ask ChatGPT", systemImage: "sparkle.magnifyingglass")
            }
            .tint(.purple)
          }
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .scrollEdgeEffect(
      edges: SubtitleScrollEdgeMask.edges,
      length: SubtitleScrollEdgeMask.length,
      threshold: SubtitleScrollEdgeMask.threshold,
      animation: SubtitleScrollEdgeMask.animation
    )
    .accessibilityIdentifier("verticalSubtitles")
  }

  private func row(at index: Int, cue: Subtitle.Cue, currentCueStartTime: Double?) -> some View {
    let style: SubtitleRowView.Style = switch layout {
    case .vertical: .row
    case .horizontal: .inline
    }
    return SubtitleRowView(
      cue: cue,
      currentTime: currentTime,
      isCurrent: cue.id == currentCueID,
      isBookmarked: bookmarkedCueIDs.contains(cue.id),
      canMergeWithPrevious: index > 0,
      canMergeWithNext: index < cues.count - 1,
      style: style,
      playbackPhase: .init(cue: cue, currentCueStartTime: currentCueStartTime),
      isTrackingEnabled: isTrackingEnabled,
      onAction: { action in
        switch action {
        case .focus(let focus):
          onFocus(focus)
        case .tap:
          onAction(.tap(time: cue.startTime))
        case .setRepeatA:
          onAction(.setRepeatA(time: cue.startTime))
        case .setRepeatB:
          onAction(.setRepeatB(time: cue.endTime))
        case .setRepeatRange:
          // Use next cue's startTime as end to handle overlapping cues
          let endTime = cues[safe: index + 1]?.startTime ?? cue.endTime
          onAction(.setRepeatRange(startTime: cue.startTime, endTime: endTime))
        case .askChatGPT:
          onAction(.askChatGPT(cue: cue))
        case .translate:
          onAction(.translate(cue: cue))
        case .askChatGPTSelection(let selectedText):
          onManualInteraction()
          onAction(.askChatGPTSelection(text: selectedText, context: cue.decodedText))
        case .toggleBookmark:
          onAction(.toggleBookmark(cue: cue))
        case .mergeWithPrevious:
          onAction(.merge(cueID: cue.id, direction: .previous))
        case .mergeWithNext:
          onAction(.merge(cueID: cue.id, direction: .next))
        case .split(let selection):
          onManualInteraction()
          onAction(.split(cueID: cue.id, selection: selection))
        case .pauseTracking:
          onManualInteraction()
        }
      }
    )
  }
}


// MARK: - Array Safe Subscript

extension Array {
  subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}

// MARK: - Previews

#Preview("Subtitle List") {
  SubtitleListPreview(layout: .vertical)
}

#Preview("Horizontal Subtitles") {
  SubtitleListPreview(layout: .horizontal)
}

private struct SubtitleListPreview: View {

  let currentTime: CurrentTime = {
    let time = CurrentTime()
    time.value = 4
    return time
  }()

  @State private var isTrackingEnabled: Bool = true
  @State var layout: SubtitleListView.Layout

  var body: some View {
    SubtitleListView(
      cues: [
        Subtitle.Cue(
          id: 1,
          startTime: 0,
          endTime: 3,
          text: "Hello, world!",
          wordTimings: nil
        ),
        Subtitle.Cue(
          id: 2,
          startTime: 3,
          endTime: 6,
          text: "This is a longer subtitle that stays on one line and continues horizontally without wrapping or being cut off.",
          wordTimings: nil
        ),
        Subtitle.Cue(
          id: 3,
          startTime: 6,
          endTime: 9,
          text: "Testing the subtitle list view.",
          wordTimings: nil
        ),
      ],
      currentTime: currentTime,
      currentCueID: 2,
      isLoading: false,
      error: nil,
      bookmarkedCueIDs: [2],
      layout: $layout,
      isTrackingEnabled: $isTrackingEnabled,
      onAction: { _ in }
    )
  }

}
