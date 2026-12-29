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

  #if os(iOS)
  @State private var wordPress: TranscriptSelection.Start?
  #else
  @State private var selectionAnchor: Subtitle.Cue.ID?
  @State private var returnAnchor: Subtitle.Cue.ID?
  #endif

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
        #if os(iOS)
        subtitleList
          .accessibilityHidden(wordPress != nil)
          .overlay(alignment: .bottomTrailing) {
            if let wordPress {
              TranscriptSelection(start: wordPress)
                .background(.background)
                .overlay(alignment: .bottomTrailing) {
                  Button("Done") { self.wordPress = nil }
                    .buttonStyle(.glassProminent)
                    .padding(12)
                }
            } else {
              trackingButton
            }
          }
        #else
        if let selectionAnchor {
          selectionContent(startID: selectionAnchor)
        } else {
          subtitleList
            .overlay(alignment: .bottomTrailing) {
              trackingButton
            }
        }
        #endif
      }
    }
    .onChange(of: isTrackingEnabled) { _, enabled in
      if enabled { endSelection() }
    }
    .onChange(of: isLoading) { _, loading in
      if loading { endSelection() }
    }
  }

  private func endSelection() {
    #if os(iOS)
    wordPress = nil
    #else
    selectionAnchor = nil
    returnAnchor = nil
    #endif
  }

  #if os(macOS)
  // Keep the entire document laid out only while selecting. Lazy row changes
  // reset TextSelectionGroup's selection as the user scrolls.
  private func selectionContent(startID: Subtitle.Cue.ID) -> some View {
    ScrollViewReader { proxy in
      ScrollView {
        TextSelectionGroup {
          VStack(alignment: .leading, spacing: 16) {
            ForEach(cues) { cue in
              SelectableText(cue.decodedText)
                .font(.system(size: 18, weight: .bold))
                .lineSpacing(10)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(.tint)
                .id(cue.id)
            }
          }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
      }
      .onAppear { proxy.scrollTo(startID, anchor: .center) }
      .safeAreaInset(edge: .bottom, alignment: .trailing) {
        Button("Done") {
          returnAnchor = startID
          selectionAnchor = nil
        }
        .buttonStyle(.glassProminent)
        .padding(12)
      }
    }
  }

  #endif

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

  #if os(iOS)
  private func beginSelection(_ start: TranscriptSelection.Start) {
    isTrackingEnabled = false
    wordPress = start
  }
  #else
  private func beginSelection(_ id: Subtitle.Cue.ID) {
    isTrackingEnabled = false
    selectionAnchor = id
  }
  #endif

  private var subtitleList: some View {
    ScrollViewReader { proxy in
      SubtitleScrollContent(
        cues: cues,
        currentTime: currentTime,
        currentCueID: currentCueID,
        bookmarkedCueIDs: bookmarkedCueIDs,
        onAction: onAction,
        onSelectAcrossSubtitles: beginSelection,
        onSelectionChanged: { hasSelection in
          if hasSelection {
            isTrackingEnabled = false
          }
        }
      )
      #if os(macOS)
      .onAppear {
        if let returnAnchor {
          proxy.scrollTo(returnAnchor, anchor: .center)
          self.returnAnchor = nil
        }
      }
      #endif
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
  #if os(iOS)
  let onSelectAcrossSubtitles: (TranscriptSelection.Start) -> Void
  #else
  let onSelectAcrossSubtitles: (Subtitle.Cue.ID) -> Void
  #endif
  var onSelectionChanged: ((Bool) -> Void)?

  var body: some View {
    List {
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
            #if os(iOS)
            case .pressWord(let range, let origin, let gesture):
              onSelectAcrossSubtitles(.init(cues: cues, index: index, range: range, origin: origin, gesture: gesture))
            #else
            case .selectAcrossSubtitles:
              onSelectAcrossSubtitles(cue.id)
            #endif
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
              onSelectionChanged?(true)
              onAction(.askChatGPTSelection(text: selectedText, context: cue.decodedText))
            case .toggleBookmark:
              onAction(.toggleBookmark(cue: cue))
            case .mergeWithPrevious:
              onAction(.merge(cueID: cue.id, direction: .previous))
            case .mergeWithNext:
              onAction(.merge(cueID: cue.id, direction: .next))
            case .split(let selection):
              onSelectionChanged?(true)
              onAction(.split(cueID: cue.id, selection: selection))
            }
          }
        )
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
