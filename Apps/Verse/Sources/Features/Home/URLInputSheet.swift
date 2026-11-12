import VerseLibrary
//
//  URLInputSheet.swift
//  YouTubeSubtitle
//
//  Created by Hiroshi Kimura on 2025/12/04.
//

import SwiftUI
#if os(iOS)
import UIKit
#endif

struct URLInputSheet: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @State private var input = Input()
  #if os(iOS)
  @State private var pasteboardChangeCount: Int?
  #endif
  @State private var loadedMetadata: VideoMetadata?
  @State private var isLoadingMetadata: Bool = false
  @State private var currentVideoID: YouTubeContentID?
  @FocusState private var isTextFieldFocused: Bool

  let onSubmit: (String) -> Void

  var body: some View {

    VStack(spacing: 24) {
      VStack(alignment: .leading, spacing: 8) {
        Text("YouTube URL")
          .font(.subheadline)
          .foregroundStyle(.secondary)

        HStack(spacing: 8) {
          Image(systemName: "link")
            .foregroundStyle(.secondary)
            .font(.system(size: 16, weight: .medium))

          TextField("Paste YouTube URL", text: $input.text)
            .textContentType(.URL)
            #if os(iOS)
              .keyboardType(.URL)
              .autocapitalization(.none)
            #endif
            .focused($isTextFieldFocused)
            .onSubmit {
              submitURL()
            }

          if !input.text.isEmpty {
            Button {
              input.text = ""
            } label: {
              Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .background(Color.gray.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 12))
      }

      // Preview Section
      metadataPreviewView

      Button {
        submitURL()
      } label: {
        Text("Open Video")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .disabled(!canSubmit)

      Spacer()
    }
    .padding(20)
    .frame(maxWidth: 560)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    #if os(macOS)
    // macOS sizes a sheet to its content instead of a detent.
    .frame(minWidth: 460, minHeight: 300)
    #endif
    .navigationTitle("Enter URL")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("Cancel") {
          dismiss()
        }
      }
    }
    .onChange(of: input.text) { _, newValue in
      updateVideoID(from: newValue)
    }
    #if os(iOS)
    .onChange(of: scenePhase, initial: true) { _, phase in
      if phase == .active {
        pasteboardChangeCount = UIPasteboard.general.changeCount
      } else {
        pasteboardChangeCount = nil
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in
      guard scenePhase == .active else { return }
      pasteboardChangeCount = UIPasteboard.general.changeCount
    }
    .task(id: pasteboardChangeCount) {
      await autofillFromPasteboard()
    }
    #endif
    .task(id: currentVideoID) {
      await fetchMetadata()
    }
  }

  // MARK: - Preview View

  @ViewBuilder
  private var metadataPreviewView: some View {
    if isLoadingMetadata {
      HStack {
        ProgressView()
        Text("Loading...")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 16)
    } else if let metadata = loadedMetadata,
              metadata.title != nil || metadata.thumbnailURL != nil {
      HStack(spacing: 12) {
        // Thumbnail
        if let thumbnailURLString = metadata.thumbnailURL,
           let thumbnailURL = URL(string: thumbnailURLString) {
          RemoteThumbnailImage(url: thumbnailURL)
          .frame(width: 100, height: 56)
          .clipShape(RoundedRectangle(cornerRadius: 8))
        }

        // Title
        VStack(alignment: .leading, spacing: 4) {
          if let title = metadata.title {
            Text(title)
              .font(.subheadline)
              .fontWeight(.medium)
              .lineLimit(2)
          }
          if let author = metadata.author {
            Text(author)
              .font(.caption)
              .foregroundStyle(.secondary)
              .lineLimit(1)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .padding(12)
      .background(Color.gray.opacity(0.1))
      .clipShape(RoundedRectangle(cornerRadius: 12))
    }
  }

  // MARK: - Private Methods

  #if os(iOS)
  private func autofillFromPasteboard() async {
    let pasteboard = UIPasteboard.general
    guard scenePhase == .active,
          let changeCount = pasteboardChangeCount,
          input.beginPasteboardRead(changeCount: changeCount, isFocused: isTextFieldFocused)
    else { return }

    defer {
      if Task.isCancelled {
        input.cancelPasteboardRead(changeCount: changeCount)
      }
    }

    // Classify without reading content; only URL-like items need paste permission.
    let patterns = try? await pasteboard.detectedPatterns(for: [\.probableWebURL])
    guard !Task.isCancelled,
          scenePhase == .active,
          pasteboard.changeCount == changeCount,
          input.text.isEmpty,
          !isTextFieldFocused,
          patterns?.contains(\.probableWebURL) == true,
          let text = pasteboard.string
    else { return }

    guard !Task.isCancelled,
          scenePhase == .active,
          pasteboard.changeCount == changeCount
    else { return }

    input.autofill(text, changeCount: changeCount, isFocused: isTextFieldFocused)
  }
  #endif

  private func updateVideoID(from urlText: String) {
    guard let url = URL(string: urlText), !urlText.isEmpty else {
      currentVideoID = nil
      loadedMetadata = nil
      return
    }

    let videoID = YouTubeURLParser.extractVideoID(from: url)
    if videoID != currentVideoID {
      currentVideoID = videoID
      loadedMetadata = nil
    }
  }

  private func fetchMetadata() async {
    guard let videoID = currentVideoID else {
      isLoadingMetadata = false
      return
    }

    isLoadingMetadata = true
    let metadata = await VideoMetadataFetcher.fetch(videoID: videoID)

    // Check if task was not cancelled and videoID is still current
    guard currentVideoID == videoID else { return }

    loadedMetadata = metadata
    isLoadingMetadata = false
  }

  private var canSubmit: Bool {
    guard let metadata = loadedMetadata else { return false }
    return metadata.title != nil || metadata.thumbnailURL != nil
  }

  private var isValidURL: Bool {
    guard let url = URL(string: input.text), !input.text.isEmpty else {
      return false
    }
    return YouTubeURLParser.extractVideoID(from: url) != nil
  }

  private func submitURL() {
    guard canSubmit else { return }
    onSubmit(input.text)
    dismiss()
  }
}

extension URLInputSheet {

  struct Input {

    var text: String = ""
    private var lastPasteboardChangeCount: Int?

    mutating func beginPasteboardRead(changeCount: Int, isFocused: Bool) -> Bool {
      guard text.isEmpty,
            !isFocused,
            lastPasteboardChangeCount != changeCount
      else { return false }

      lastPasteboardChangeCount = changeCount
      return true
    }

    mutating func autofill(_ candidate: String, changeCount: Int, isFocused: Bool) {
      guard text.isEmpty,
            !isFocused,
            lastPasteboardChangeCount == changeCount,
            let url = YouTubeURLParser.pasteboardURL(from: candidate)
      else { return }

      text = url.absoluteString
    }

    mutating func cancelPasteboardRead(changeCount: Int) {
      guard lastPasteboardChangeCount == changeCount else { return }
      lastPasteboardChangeCount = nil
    }

  }

}

#Preview {
  URLInputSheet { url in
    print("URL: \(url)")
  }
}
