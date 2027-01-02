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
import TextSelectionGroup
import Translation

// MARK: - Subtitle List View Container

/// Container that connects SubtitleListView to PlayerModel.
/// This isolates model observation so only this view re-renders when model.currentTime changes,
/// preventing unnecessary re-renders of the parent PlayerView.
struct SubtitleListViewContainer: View {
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
      isTrackingEnabled: $isTrackingEnabled,
      onAction: onAction
    )
  }
}

// MARK: - Subtitle List View

struct SubtitleListView: View {
  let cues: [Subtitle.Cue]
  let currentTime: CurrentTime
  let currentCueID: Subtitle.Cue.ID?
  let isLoading: Bool
  let error: String?
  /// IDs of bookmarked cues in the current transcript, used to mark rows
  let bookmarkedCueIDs: Set<Subtitle.Cue.ID>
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
        subtitleList
          .overlay(alignment: .bottomTrailing) {
            trackingButton
          }
      }
    }

  }

  private var trackingButton: some View {
    Button {
      isTrackingEnabled.toggle()
    } label: {
      Image(
        systemName: "arrow.up.left.circle"
      )
      .font(.system(size: 28))
      .foregroundStyle(isTrackingEnabled ? .primary : .secondary)
    }
    .buttonStyle(.glassProminent)
    .frame(width: 48, height: 48)
    .padding(12)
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
        cues: cues,
        currentTime: currentTime,
        currentCueID: currentCueID,
        bookmarkedCueIDs: bookmarkedCueIDs,
        onAction: onAction,
        onSelectionChanged: { hasSelection in
          if hasSelection {
            isTrackingEnabled = false
          }
        },
        onSwipe: { isTrackingEnabled = false }
      )
      .onScrollPhaseChange { _, newPhase in
        if newPhase == .interacting {
          isTrackingEnabled = false
        }
      }
      .onChange(of: currentCueID, initial: true) { _, newID in
        guard let newID, isTrackingEnabled else { return }
        withAnimation(.bouncy) {
          proxy.scrollTo(newID, anchor: .center)
        }
      }
      .onChange(of: isTrackingEnabled) { _, isEnabled in
        guard isEnabled, let currentCueID else { return }
        withAnimation(.bouncy) {
          proxy.scrollTo(currentCueID, anchor: .center)
        }
      }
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
  let cues: [Subtitle.Cue]
  let currentTime: CurrentTime
  let currentCueID: Subtitle.Cue.ID?
  let bookmarkedCueIDs: Set<Subtitle.Cue.ID>
  let onAction: (SubtitleAction) -> Void
  var onSelectionChanged: ((Bool) -> Void)?
  /// Called when the actions of a swiped row open.
  let onSwipe: () -> Void
  @State private var swipeCount = 0

  /// The selection highlight does not move with a swiped row, so a swipe clears it.
  private func onSwipePresentationChanged(_ isPresented: Bool) {
    if isPresented {
      swipeCount += 1
      onSwipe()
    }
  }

  private func actions(for id: Int, text: String, range: Range<Int>) -> [TextSelectionAction] {
    guard let cue = cues.first(where: { $0.id == id }) else { return [] }
    let snapped = WordBoundary.snapToWordBoundaries(in: text, range: NSRange(range))
    guard let indices = Range(snapped, in: text) else { return [] }
    var actions: [TextSelectionAction] = []
    if SelectableSubtitleTextView.canSplit(text: text, at: snapped) {
      actions.append(TextSelectionAction(SelectableSubtitleTextView.splitActionTitle, systemImage: "scissors") {
        onAction(.split(cueID: id, selection: .init(utf16Range: snapped.location..<NSMaxRange(snapped))))
      })
    }
    actions.append(askChatGPT(text: String(text[indices]), context: cue.decodedText))
    return actions
  }

  private func askChatGPT(text: String, context: String) -> TextSelectionAction {
    TextSelectionAction("Ask ChatGPT", systemImage: "sparkle.magnifyingglass") {
      onAction(.askChatGPTSelection(text: text, context: context))
    }
  }

  var body: some View {
    let currentIndex = cues.firstIndex { $0.id == currentCueID }
      ?? cues.firstIndex { $0.startTime > currentTime.value } ?? cues.count
    ScrollView {
      TextSelectionGroup(
        selectsWordOnTap: true,
        clearTrigger: swipeCount,
        onSelectionChanged: onSelectionChanged,
        actions: actions,
        spanningActions: { text, context in [askChatGPT(text: text, context: context)] }
      ) {
        VStack(spacing: 0) {
          ForEach(cues.enumerated(), id: \.element.id) { index, cue in
            SubtitleRowView(
              cue: cue,
              currentTime: currentTime,
              isCurrent: cue.id == currentCueID,
              isBookmarked: bookmarkedCueIDs.contains(cue.id),
              canMergeWithPrevious: index > 0,
              canMergeWithNext: index < cues.count - 1,
              onAction: { action in
                switch action {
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
                case .toggleBookmark:
                  onAction(.toggleBookmark(cue: cue))
                case .mergeWithPrevious:
                  onAction(.merge(cueID: cue.id, direction: .previous))
                case .mergeWithNext:
                  onAction(.merge(cueID: cue.id, direction: .next))
                }
              },
              isPlayed: index < currentIndex
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 3)
            #if os(iOS)
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
              Button {
                onAction(.translate(cue: cue))
              } label: {
                Label("Translate", systemImage: "character.book.closed")
              }
              .tint(.blue)

              let isBookmarked = bookmarkedCueIDs.contains(cue.id)
              Button {
                onAction(.toggleBookmark(cue: cue))
              } label: {
                Label(
                  isBookmarked ? "Remove Bookmark" : "Bookmark",
                  systemImage: isBookmarked ? "bookmark.slash" : "bookmark"
                )
              }
              .tint(.orange)
            } onPresentationChanged: {
              onSwipePresentationChanged($0)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
              Button {
                onAction(.askChatGPT(cue: cue))
              } label: {
                Label("Ask ChatGPT", systemImage: "sparkle.magnifyingglass")
              }
              .tint(.purple)
            } onPresentationChanged: {
              onSwipePresentationChanged($0)
            }
            #endif
            .id(cue.id)
          }
        }
      }
    }
    #if os(iOS)
    .swipeActionsContainer()
    #endif
    .scrollEdgeEffect()
  }
}


// MARK: - Array Safe Subscript

extension Array {
  subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}

// MARK: - HTML Decoding Extension

#Preview("Subtitle List") {
  struct PreviewWrapper: View {
    let currentTime: CurrentTime = {
      let time = CurrentTime()
      time.value = 4
      return time
    }()

    @State private var isTrackingEnabled: Bool = true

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
            text: "This is a test subtitle.",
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
        currentCueID: nil,
        isLoading: false,
        error: nil,
        bookmarkedCueIDs: [2],
        isTrackingEnabled: $isTrackingEnabled,
        onAction: { _ in }
      )
    }
  }
  return PreviewWrapper()
}
