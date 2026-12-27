import VerseLibrary
//
//  PlayerView.swift
//  YouTubeSubtitle
//
//  Created by Hiroshi Kimura on 2025/11/30.
//

import AVKit
import MuComponents
import ObjectEdge
import SwiftData
import SwiftUI
import TipKit
import Translation
import YouTubeKit

struct PlayerView: View {
  private var featureFlags = FeatureFlags()
  @AppStorage(ExplanationLanguage.storageKey) private var explanationLanguage: ExplanationLanguage = .system
  private enum PendingTranscriptionRequest {
    case background(showLoadingState: Bool)
    case progressSheet
  }

  private enum ContentVisibility {
    case both
    case playerOnly
    case subtitlesOnly
  }

  let videoItem: VideoItem

  @Environment(\.modelContext) private var modelContext
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @Environment(\.verticalSizeClass) private var verticalSizeClass
  @Environment(\.openURL) private var openURL
  @Environment(DownloadManager.self) private var downloadManager
  @Environment(TranscriptionService.self) private var transcription
  @Environment(VideoItemService.self) private var historyService
  @ObjectEdge private var model = PlayerModel()

  // Subtitle state
  @State private var currentSubtitles: Subtitle?
  @State private var isLoadingSubtitles: Bool = false
  @State private var subtitleError: String?

  // Sheet state
  @State private var showDownloadView: Bool = false
  @State private var showBookmarkList: Bool = false
  @State private var showSubtitleSearch: Bool = false
  #if DEBUG
    @AppStorage(VerseChatGPTSettings.enabledKey) private var inAppChatGPTEnabled = false
    @State private var explanation: ChatGPTExplanationSheet.Request?
  #endif

  /// Retained across search sheet presentations so results are preserved
  @State private var subtitleSearchQuery: String = ""

  /// Auto-scroll tracking for the subtitle display.
  /// Owned here so jumps (search, bookmarks) can re-enable it.
  @State private var isSubtitleTrackingEnabled: Bool = true

  // UI state
  @State private var height: CGFloat = 0
  @State private var contentVisibility: ContentVisibility = .both

  // Transcription state
  @State private var isTranscribing: Bool = false
  @State private var transcriptionState: TranscriptionService.TranscriptionState = .idle
  @State private var showTranscriptionSheet: Bool = false

  // Subtitle interaction state
  @State private var selectedCueForTranslation: Subtitle.Cue?
  @State private var subtitleEditErrorMessage: String = ""
  @State private var isShowingSubtitleEditError: Bool = false
  @State private var pendingTranscriptionRequest: PendingTranscriptionRequest?
  @State private var isShowingEditedSubtitleReplacementConfirmation: Bool = false

  // On-device transcribe state
  @State private var onDeviceTranscribeViewModel = OnDeviceTranscribeViewModel()

  // Settings
  @AppStorage("autoTranscribeEnabled") private var autoTranscribeEnabled: Bool =
    true

  // Playback position state
  @State private var savePositionTask: Task<Void, Never>?
  @State private var hasRestoredPosition: Bool = false

  @State private var bottomHeight: CGFloat = 0

  // Computed property to access videoID from the entity
  private var videoID: YouTubeContentID { videoItem.videoID }

  /// IDs of cues in the current transcript that have a bookmark, used to mark
  /// subtitle rows as bookmarked. Matching is time-based (see
  /// `SubtitleBookmark.matches`) so it survives re-transcription.
  private var bookmarkedCueIDs: Set<Subtitle.Cue.ID> {
    let bookmarks = videoItem.subtitleBookmarks
    guard !bookmarks.isEmpty, let cues = currentSubtitles?.cues else {
      return []
    }
    return Set(
      cues
        .filter { cue in bookmarks.contains { $0.matches(cue) } }
        .map(\.id)
    )
  }

  /// Whether to cap the player and reader to readable widths. Mac windows
  /// have no size classes and are wide unless the user narrows them, which
  /// the caps already handle.
  private var usesWideLayout: Bool {
    #if os(macOS)
    true
    #else
    horizontalSizeClass == .regular && verticalSizeClass == .regular
    #endif
  }

  private var playerContentMaxWidth: CGFloat? {
    usesWideLayout ? 1080 : nil
  }

  private var readableContentMaxWidth: CGFloat? {
    usesWideLayout ? 960 : nil
  }

  private var isPlayerCollapsed: Bool {
    switch contentVisibility {
    case .both, .playerOnly:
      return false
    case .subtitlesOnly:
      return true
    }
  }

  private var areSubtitlesHidden: Bool {
    switch contentVisibility {
    case .both, .subtitlesOnly:
      return false
    case .playerOnly:
      return true
    }
  }

  /// Returns true when transcription is actively in progress (preparing or transcribing)
  /// Used to prevent interactive dismissal of the sheet during processing
  private var isTranscriptionInProgress: Bool {
    switch transcriptionState {
    case .preparingAssets, .transcribing:
      return true
    case .idle, .completed, .failed:
      return false
    }
  }

  /// Determines the phase to display for the OnDeviceTranscribeButton.
  /// Prioritizes ViewModel's processing state over subtitle existence check.
  private var transcriptionButtonPhase: OnDeviceTranscribeViewModel.Phase {
    let vmPhase = onDeviceTranscribeViewModel.phase
    switch vmPhase {
    case .fetchingStreams, .downloading, .transcribing, .failed:
      return vmPhase
    case .idle, .completed:
      // Only show completed if subtitles have word timing (from on-device transcription)
      if let subtitles = currentSubtitles,
        !needsOnDeviceTranscription(subtitles)
      {
        return .completed
      }
      return .idle
    }
  }

  var body: some View {
    playerContent
      .onChange(of: videoItem.transcriptData) { _, _ in
        currentSubtitles = videoItem.cachedSubtitles
        model.cues = currentSubtitles?.cues ?? []
        isLoadingSubtitles = false
        subtitleError = nil
      }
      .onChange(of: videoItem.downloadedFileName) { _, file in
        if !videoItem.isYouTubeSource, file != nil, model.controller == nil {
          model.loadVideo(videoItem: videoItem)
          loadSubtitles(videoID: videoID)
        }
      }
  }

  @ViewBuilder
  private var playerContent: some View {
    if let controller = model.controller {

      ZStack {

        VStack {
          PlayerHeightCapLayout(reservesSubtitleSpace: !areSubtitlesHidden) {
            VideoPlayerSection(
              controller: controller,
              isAudioOnly: videoItem.isAudioOnly,
              title: videoItem.title,
              maxWidth: playerContentMaxWidth
            )
            .compositingGroup()
            .animation(.smooth) {
              $0.opacity(isPlayerCollapsed ? 0 : 1)
                .scaleEffect(isPlayerCollapsed ? 0.95 : 1, anchor: .center)
            }
          }
          .onGeometryChange(for: CGFloat.self, of: \.size.height) { newValue in
            self.height = newValue
          }
        }
        .frame(maxHeight: .infinity, alignment: .top)

        if !areSubtitlesHidden {
          VStack {
            Color.clear
              .animation(.smooth) {
                $0
                  .frame(height: isPlayerCollapsed ? 0 : height)
              }

            VStack {
              Button(action: togglePlayerCollapsed) {
                HStack(spacing: 6) {
                  Image(
                    systemName: isPlayerCollapsed ? "chevron.down" : "chevron.up"
                  )
                  .font(.system(size: 12, weight: .semibold))
                  Text(isPlayerCollapsed ? "Show Player" : "Hide Player")
                    .font(.caption)
                }
                .foregroundStyle(.secondary)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
              }
              .buttonStyle(.plain)

              subtitleSection
            }
            .frame(maxWidth: readableContentMaxWidth)
            .frame(maxWidth: .infinity)
          }
        }

      }
      .onChange(of: model.isControllerReady) { _, isReady in
        // Restore playback position when player is ready (after priming for YouTube)
        if isReady && !hasRestoredPosition {
          hasRestoredPosition = true
          restorePlaybackPosition()
          startPeriodicPositionSaving()
        }
      }
      .safeAreaInset(
        edge: .bottom,
        content: {
          SizingContainer(height: $bottomHeight) {

            PlayerControls(model: model)
              .padding(.horizontal, 16)
              #if os(macOS)
              // A Mac window has no bottom safe area to lift the panel off its edge.
              .padding(.bottom, 12)
              #endif
              .frame(maxWidth: readableContentMaxWidth)
              .frame(maxWidth: .infinity)
              .fixedSize(
                horizontal: false,
                vertical: true
              )
              .onGeometryChange(
                for: CGFloat.self,
                of: \.size.height,
                action: { _, new in
                  bottomHeight = new
                }
              )
          }
          // Blocks touches from reaching content behind the transparent inset.
          .background(Color.clear.contentShape(.rect))
        }
      )
      .animation(.snappy, value: bottomHeight)
      .background(.appPlayerBackground)
      .toolbar {
        toolbarContent
      }
      #if os(macOS)
      // Names the window in the Window menu and Mission Control.
      .navigationTitle(videoItem.title ?? "Verse")
      #endif
      .focusedSceneValue(\.playerCommandTarget, commandTarget(model: model))
      #if DEBUG
        .sheet(item: $explanation) { request in
          ChatGPTExplanationSheet(request: request)
        }
      #endif
      // `.form` sizing gives list sheets a usable size on macOS, where a
      // sheet otherwise shrinks to its content; it is iPad's default anyway.
      .sheet(isPresented: $showDownloadView) {
        NavigationStack {
          DownloadView(videoID: videoID)
        }
        .presentationSizing(.form)
      }
      .sheet(isPresented: $showBookmarkList) {
        NavigationStack {
          BookmarkListView(
            videoItem: videoItem,
            onSelect: { bookmark in
              isSubtitleTrackingEnabled = true
              model.seek(to: bookmark.startTime)
              showBookmarkList = false
            },
            onDelete: { bookmark in
              try? historyService.content.deleteSubtitleBookmark(bookmark)
            }
          )
          .sheetDoneButton()
        }
        .presentationDetents([.medium, .large])
        .presentationSizing(.form)
      }
      .sheet(isPresented: $showSubtitleSearch) {
        NavigationStack {
          SubtitleSearchView(
            cues: currentSubtitles?.cues ?? [],
            query: $subtitleSearchQuery,
            onSelect: { cue in
              isSubtitleTrackingEnabled = true
              model.seek(to: cue.startTime)
              showSubtitleSearch = false
            }
          )
          .sheetDoneButton()
        }
        .presentationSizing(.form)
      }
      .sheet(isPresented: $showTranscriptionSheet) {
        TranscriptionProgressSheet(
          transcriptionState: transcriptionState,
          onStart: {
            transcribeVideo()
          },
          onDismiss: {
            showTranscriptionSheet = false
          }
        )
        .presentationDetents([.medium])
        .presentationDragIndicator(
          isTranscriptionInProgress ? .hidden : .visible
        )
        .interactiveDismissDisabled(isTranscriptionInProgress)
      }
      .translationPresentation(
        isPresented: Binding(
          get: { selectedCueForTranslation != nil },
          set: { if !$0 { selectedCueForTranslation = nil } }
        ),
        text: selectedCueForTranslation?.decodedText ?? ""
      )
      .confirmationDialog(
        "Replace Edited Subtitles?",
        isPresented: $isShowingEditedSubtitleReplacementConfirmation,
        titleVisibility: .visible
      ) {
        Button("Replace and Transcribe", role: .destructive) {
          guard let request = pendingTranscriptionRequest else { return }
          pendingTranscriptionRequest = nil
          performTranscriptionRequest(request)
        }
        Button("Cancel", role: .cancel) {
          pendingTranscriptionRequest = nil
        }
      } message: {
        Text("Transcription will replace the subtitle chunks you edited manually.")
      }
      .alert("Unable to Edit Subtitle", isPresented: $isShowingSubtitleEditError) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(subtitleEditErrorMessage)
      }
      .onDisappear {
        // Save playback position before leaving
        savePlaybackPosition()
        // Cancel periodic save task
        savePositionTask?.cancel()
        savePositionTask = nil
        model.cleanup()
      }
      .onChange(of: scenePhase) { _, newPhase in
        model.handleScenePhaseChange(to: newPhase)
        // Save playback position when app goes to background
        if newPhase == .background {
          savePlaybackPosition()
        }
      }
      .onChange(of: videoItem.isDownloaded) { _, isDownloaded in
        // When download completes, automatically switch to local playback
        if isDownloaded, model.playbackSource == .youtube,
          let fileURL = videoItem.downloadedFileURL
        {
          model.localFileURL = fileURL
          model.switchToLocal()
        }
      }
      .onChange(of: currentSubtitles?.cues) { _, newCues in
        // Update model's cues when subtitles change
        model.cues = newCues ?? []
      }
    } else if !videoItem.isYouTubeSource, videoItem.downloadedFileURL == nil {
      ContentUnavailableView(
        "Waiting for Media", systemImage: "icloud.and.arrow.down",
        description: Text("The original file is downloading from iCloud. Check Settings for sync status.")
      )
    } else if let loadErrorMessage = model.loadErrorMessage {
      ContentUnavailableView(
        "Media Unavailable",
        systemImage: "exclamationmark.triangle",
        description: Text(loadErrorMessage)
      )
    } else {
      ProgressView()
        .onAppear {
          model.loadVideo(videoItem: videoItem)
          loadSubtitles(videoID: videoID)
        }
    }
  }

  @ToolbarContentBuilder
  var toolbarContent: some ToolbarContent {
    ToolbarItem(placement: .primaryAction) {
      Button(action: toggleSubtitles) {
        Label(
          areSubtitlesHidden ? "Show Subtitles" : "Hide Subtitles",
          systemImage: areSubtitlesHidden ? "captions.bubble" : "captions.bubble.fill"
        )
        .labelStyle(.iconOnly)
      }
    }

    ToolbarItem(placement: .primaryAction) {
      HStack(spacing: 16) {
        // On-device transcribe button (only when no local file exists)
        if model.localFileURL == nil {
          OnDeviceTranscribeButton(
            phase: transcriptionButtonPhase,
            action: {
              requestTranscription(
                .background(
                  showLoadingState: currentSubtitles?.cues.isEmpty ?? true
                )
              )
            }
          )
          .popoverTip(TranscribeTip())
        }

        Button {
          showSubtitleSearch = true
        } label: {
          Label("Search Subtitles", systemImage: "magnifyingglass")
        }
        .disabled(currentSubtitles?.cues.isEmpty ?? true)

        Button {
          showBookmarkList = true
        } label: {
          Label("Bookmarks", systemImage: "bookmark")
        }

        SubtitleManagementView(
          videoID: videoID,
          hasYouTubeSource: videoItem.isYouTubeSource,
          subtitles: currentSubtitles,
          localFileURL: model.localFileURL,
          playbackSource: model.playbackSource,
          onSubtitlesImported: { subtitles in
            currentSubtitles = subtitles
          },
          onPlaybackSourceChange: { source in
            if source == .youtube {
              model.switchToYouTube(videoID: videoID.rawValue)
            } else {
              model.switchToLocal()
            }
          },
          onLocalVideoDeleted: {
            model.localFileURL = nil
          },
          onTranscribe: {
            requestTranscription(.progressSheet)
          },
          isTranscribing: isTranscribing
        )

        if videoItem.isYouTubeSource
          && featureFlags.isDownloadFeatureEnabled
        {
          DownloadButton(
            state: downloadButtonState,
            onTap: { showDownloadView = true }
          )
        }
      }
    }
  }

  private func toggleSubtitles() {
    if areSubtitlesHidden {
      contentVisibility = .both
    } else {
      contentVisibility = .playerOnly
    }
  }

  private func togglePlayerCollapsed() {
    withAnimation(.smooth) {
      if isPlayerCollapsed {
        contentVisibility = .both
      } else {
        contentVisibility = .subtitlesOnly
      }
    }
  }

  // MARK: - Subtitle Section

  private var subtitleSection: some View {
    VStack(alignment: .leading, spacing: 0) {
      SubtitleListViewContainer(
        model: model,
        cues: currentSubtitles?.cues ?? [],
        isLoading: isLoadingSubtitles,
        error: subtitleError,
        bookmarkedCueIDs: bookmarkedCueIDs,
        isTrackingEnabled: $isSubtitleTrackingEnabled,
        onAction: { action in
          switch action {
          case .tap(let time):
            model.seek(to: time)
          case .setRepeatA(let time):
            model.repeatStartTime = time
          case .setRepeatB(let time):
            model.repeatEndTime = time
          case .setRepeatRange(let startTime, let endTime):
            model.repeatStartTime = startTime
            model.repeatEndTime = endTime
          case .askChatGPT(let cue):
            askChatGPT(text: cue.decodedText, context: buildContextForCue(cue))
          case .askChatGPTSelection(let text, let context):
            askChatGPT(text: text, context: context)
          case .translate(let cue):
            selectedCueForTranslation = cue
          case .toggleBookmark(let cue):
            try? historyService.content.toggleSubtitleBookmark(
              video: videoItem,
              cue: cue
            )
          case .merge(let cueID, let direction):
            applySubtitleEdit { subtitles in
              try SubtitleEditor.merge(
                subtitles,
                cueID: cueID,
                direction: direction
              )
            }
          case .split(let cueID, let selection):
            applySubtitleEdit { subtitles in
              try SubtitleEditor.split(
                subtitles,
                cueID: cueID,
                selection: selection
              )
            }
          }
        }
      )
    }
  }

  // MARK: - Download Button State

  private var downloadButtonState: DownloadButton.State {
    // Check active download progress first
    if let progress = downloadManager.downloadProgress(for: videoID) {
      switch progress.state {
      case .pending:
        return .pending
      case .downloading, .downloadingAudio:
        return .downloading(progress.fractionCompleted)
      case .assembling:
        return .pending
      case .completed:
        return .completed
      case .failed, .cancelled:
        return .failed
      }
    }
    // Check persisted download status from VideoItem
    if videoItem.isDownloaded {
      return .completed
    }
    return .idle
  }

  // MARK: - Commands

  private func commandTarget(model: PlayerModel) -> PlayerCommandTarget {
    PlayerCommandTarget(
      model: model,
      hasSubtitles: !(currentSubtitles?.cues.isEmpty ?? true),
      isPlayerCollapsed: isPlayerCollapsed,
      areSubtitlesHidden: areSubtitlesHidden,
      showSubtitleSearch: { showSubtitleSearch = true },
      showBookmarks: { showBookmarkList = true },
      toggleCurrentSubtitleBookmark: { toggleBookmarkForCurrentCue(model: model) },
      followCurrentSubtitle: { isSubtitleTrackingEnabled = true },
      togglePlayerCollapsed: { togglePlayerCollapsed() },
      toggleSubtitles: { toggleSubtitles() }
    )
  }

  private func toggleBookmarkForCurrentCue(model: PlayerModel) {
    guard
      let cueID = model.currentCueID,
      let cue = currentSubtitles?.cues.first(where: { $0.id == cueID })
    else { return }
    try? historyService.content.toggleSubtitleBookmark(video: videoItem, cue: cue)
  }

  // MARK: - Private Methods

  private func applySubtitleEdit(
    _ edit: (Subtitle) throws -> Subtitle
  ) {
    guard let currentSubtitles else { return }

    do {
      let editedSubtitles = try edit(currentSubtitles)
      try historyService.content.updateEditedSubtitles(
        video: videoItem,
        subtitles: editedSubtitles
      )
      isSubtitleTrackingEnabled = false
      self.currentSubtitles = editedSubtitles
    } catch {
      subtitleEditErrorMessage = error.localizedDescription
      isShowingSubtitleEditError = true
    }
  }

  private func requestTranscription(_ request: PendingTranscriptionRequest) {
    guard currentSubtitles?.manuallyEditedAt != nil else {
      performTranscriptionRequest(request)
      return
    }

    pendingTranscriptionRequest = request
    isShowingEditedSubtitleReplacementConfirmation = true
  }

  private func performTranscriptionRequest(_ request: PendingTranscriptionRequest) {
    switch request {
    case .background(let showLoadingState):
      startBackgroundTranscription(showLoadingState: showLoadingState)
    case .progressSheet:
      showTranscriptionSheet = true
    }
  }

  private func loadSubtitles(videoID: YouTubeContentID) {
    isLoadingSubtitles = true
    subtitleError = nil
    currentSubtitles = nil

    Task {
      // Check cache first
      let videoIDRaw = videoID.rawValue
      let descriptor = FetchDescriptor<VideoItem>(
        predicate: #Predicate { $0._videoID == videoIDRaw }
      )

      if let historyItem = try? modelContext.fetch(descriptor).first,
        let cached = historyItem.cachedSubtitles,
        !cached.cues.isEmpty
      {
        await MainActor.run {
          currentSubtitles = cached
          isLoadingSubtitles = false

          // Auto-start on-device transcription if needed to add word timings.
          if autoTranscribeEnabled,
            cached.manuallyEditedAt == nil,
            needsOnDeviceTranscription(cached)
          {
            startBackgroundTranscription(showLoadingState: false)
          }
        }
        return
      }

      await MainActor.run {
        if videoItem.transcript != nil {
          isLoadingSubtitles = false
          subtitleError = "Subtitles are downloading from iCloud."
          return
        }
        guard autoTranscribeEnabled else {
          isLoadingSubtitles = false
          return
        }

        startBackgroundTranscription(showLoadingState: true)
      }
    }
  }

  private func transcribeVideo() {
    guard let fileURL = model.localFileURL else { return }

    let subtitleRevision = Subtitle.RevisionSnapshot(currentSubtitles)
    let cloudRevision = videoItem.transcript?.revision
    isTranscribing = true
    transcriptionState = .idle

    Task {
      do {
        let subtitles = try await transcription.transcribe(
          fileURL: fileURL,
          locale: Locale(identifier: "en_US")
        ) { state in
          transcriptionState = state
        }

        // Update UI with transcribed subtitles and persist to SwiftData
        try await MainActor.run {
          guard subtitleRevision.matches(currentSubtitles),
            subtitleRevision.matches(videoItem.cachedSubtitles),
            cloudRevision == videoItem.transcript?.revision else {
            isTranscribing = false
            transcriptionState = .idle
            return
          }

          try historyService.content.updateCachedSubtitles(videoID: videoID, subtitles: subtitles)
          currentSubtitles = subtitles
          isTranscribing = false
          transcriptionState = .completed
        }

      } catch {
        await MainActor.run {
          transcriptionState = .failed(error.localizedDescription)
          isTranscribing = false
        }
      }
    }
  }

  /// Starts on-device transcription in the background (download + transcribe)
  private func startBackgroundTranscription(showLoadingState: Bool) {
    guard !onDeviceTranscribeViewModel.phase.isProcessing, !isTranscribing
    else { return }

    let subtitleRevision = Subtitle.RevisionSnapshot(currentSubtitles)
    let cloudRevision = videoItem.transcript?.revision

    if showLoadingState {
      isLoadingSubtitles = true
      subtitleError = nil
    }

    if let fileURL = model.localFileURL {
      startBackgroundLocalTranscription(
        fileURL: fileURL,
        showLoadingState: showLoadingState,
        subtitleRevision: subtitleRevision,
        cloudRevision: cloudRevision
      )
      return
    }

    Task {
      do {
        let subtitles =
          try await onDeviceTranscribeViewModel.startTranscription(
            videoID: videoID,
            downloadManager: downloadManager,
            transcription: transcription
          )

        try await MainActor.run {
          guard subtitleRevision.matches(currentSubtitles),
            subtitleRevision.matches(videoItem.cachedSubtitles),
            cloudRevision == videoItem.transcript?.revision else {
            isLoadingSubtitles = false
            return
          }

          try historyService.content.updateCachedSubtitles(videoID: videoID, subtitles: subtitles)
          currentSubtitles = subtitles
          subtitleError = nil
          isLoadingSubtitles = false
        }
      } catch {
        await MainActor.run {
          isLoadingSubtitles = false
          if showLoadingState {
            subtitleError = error.localizedDescription
          }
        }
      }
    }
  }

  private func startBackgroundLocalTranscription(
    fileURL: URL,
    showLoadingState: Bool,
    subtitleRevision: Subtitle.RevisionSnapshot,
    cloudRevision: String?
  ) {
    isTranscribing = true
    transcriptionState = .idle

    Task {
      do {
        let subtitles = try await transcription.transcribe(
          fileURL: fileURL,
          locale: onDeviceTranscribeViewModel.configuration.transcriptionLocale
        ) { state in
          transcriptionState = state
        }

        try await MainActor.run {
          guard subtitleRevision.matches(currentSubtitles),
            subtitleRevision.matches(videoItem.cachedSubtitles),
            cloudRevision == videoItem.transcript?.revision else {
            isLoadingSubtitles = false
            isTranscribing = false
            transcriptionState = .idle
            return
          }

          try historyService.content.updateCachedSubtitles(videoID: videoID, subtitles: subtitles)
          currentSubtitles = subtitles
          subtitleError = nil
          isLoadingSubtitles = false
          isTranscribing = false
          transcriptionState = .completed
        }
      } catch {
        await MainActor.run {
          isLoadingSubtitles = false
          isTranscribing = false
          transcriptionState = .failed(error.localizedDescription)
          if showLoadingState {
            subtitleError = error.localizedDescription
          }
        }
      }
    }
  }

  /// Determines if on-device transcription is needed for the given subtitles.
  /// Returns true if subtitles are empty or don't have word-level timing (from on-device transcription).
  private func needsOnDeviceTranscription(_ subtitles: Subtitle?) -> Bool {
    guard let subtitles, !subtitles.cues.isEmpty else { return true }
    // If any cue has wordTimings, it's from on-device transcription
    return !subtitles.cues.contains { $0.hasWordTimings }
  }

  // MARK: - Playback Position

  /// Save current playback position to SwiftData for resume functionality
  private func savePlaybackPosition() {
    let position = model.currentTime.value
    let duration = model.duration
    // Only save if position is meaningful (more than 5 seconds)
    guard position > 5 else { return }
    try? historyService.content.updatePlaybackPosition(
      videoID: videoID,
      position: position,
      duration: duration > 0 ? duration : nil
    )
  }

  /// Restore saved playback position when video loads (without auto-playing)
  private func restorePlaybackPosition() {
    guard let savedPosition = videoItem.lastPlaybackPosition, savedPosition > 0
    else { return }
    model.seek(to: savedPosition)
  }

  /// Start periodic playback position saving (every 30 seconds)
  private func startPeriodicPositionSaving() {
    // Cancel any existing task
    savePositionTask?.cancel()

    savePositionTask = Task { @MainActor in
      while !Task.isCancelled {
        // Wait 30 seconds
        try? await Task.sleep(for: .seconds(30))

        guard !Task.isCancelled else { break }

        // Save position if video is playing or paused (but loaded)
        if model.isControllerReady {
          savePlaybackPosition()
        }
      }
    }
  }

  // MARK: - Ask ChatGPT

  private func askChatGPT(text: String, context: String) {
    #if DEBUG
      if inAppChatGPTEnabled {
        explanation = .init(text: text, context: context)
        return
      }
    #endif
    guard let url = ChatGPTURLBuilder.buildURL(text: text, context: context, language: explanationLanguage)
    else { return }
    openURL(url)
  }

  // MARK: - Context Building

  /// Build context string from surrounding subtitle cues for the explanation prompt.
  /// Includes 2 cues before and 2 cues after the selected cue for better context.
  private func buildContextForCue(_ cue: Subtitle.Cue) -> String {
    guard let cues = currentSubtitles?.cues,
      let currentIndex = cues.firstIndex(where: { $0.id == cue.id })
    else {
      return cue.decodedText
    }

    // Get 2 cues before and 2 cues after
    let contextRange = 2
    let startIndex = max(0, currentIndex - contextRange)
    let endIndex = min(cues.count - 1, currentIndex + contextRange)

    // Build context with the selected cue marked
    var contextLines: [String] = []
    for i in startIndex...endIndex {
      let contextCue = cues[i]
      if i == currentIndex {
        // Mark the selected cue clearly
        contextLines.append(">>> \(contextCue.decodedText) <<<")
      } else {
        contextLines.append(contextCue.decodedText)
      }
    }

    return contextLines.joined(separator: "\n")
  }
}

// MARK: - Nested Components

extension PlayerView {

  // MARK: - VideoPlayerSection

  struct VideoPlayerSection: View {
    let controller: PlayerController
    let isAudioOnly: Bool
    let title: String?
    let maxWidth: CGFloat?

    var body: some View {
      Group {
        switch controller {
        case .youtube(let controller):
          YouTubeVideoPlayer(controller: controller)
        case .local(let controller):
          if isAudioOnly {
            AudioPlayerArtwork(title: title)
          } else {
            LocalVideoPlayer(controller: controller)
          }
        }
      }
      .aspectRatio(16 / 9, contentMode: .fit)
      .frame(maxWidth: maxWidth)
      .clipShape(RoundedRectangle(cornerRadius: 24))
      .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
      .frame(maxWidth: .infinity)
      .padding(.horizontal, 16)
      .padding(.top, 16)
    }
  }

  /// Artwork displayed while an imported audio file uses the shared playback controls.
  private struct AudioPlayerArtwork: View {
    let title: String?

    var body: some View {
      ZStack {
        LinearGradient(
          colors: [
            Color.accentColor.opacity(0.45),
            Color.appPlayerBackground,
          ],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )

        VStack(spacing: 12) {
          Image(systemName: "waveform.circle.fill")
            .font(.system(size: 64))
            .foregroundStyle(.white)
            .symbolRenderingMode(.hierarchical)

          if let title {
            Text(title)
              .font(.headline)
              .foregroundStyle(.white)
              .lineLimit(2)
              .multilineTextAlignment(.center)
              .padding(.horizontal, 24)
          }
        }
      }
      .accessibilityElement(children: .combine)
      .accessibilityLabel(title.map { "Audio: \($0)" } ?? "Imported audio")
    }
  }

  // MARK: - PlayerHeightCapLayout

  /// Caps the player's height to a share of the height it is offered, so a
  /// landscape iPad or short Mac window keeps room for the subtitle reader.
  ///
  /// The cap is computed from the layout proposal instead of a measured height
  /// stored in state: feeding the measurement back into the player's frame
  /// never settled on iPadOS 26.5 and pinned the main thread in layout.
  struct PlayerHeightCapLayout: Layout {
    let reservesSubtitleSpace: Bool

    /// Height the subtitle reader keeps under the player.
    var minimumSubtitleHeight: CGFloat = 280
    /// Share of the offered height the player may always use, so short
    /// windows still show a usable player.
    var minimumPlayerShare: CGFloat = 0.4

    func sizeThatFits(
      proposal: ProposedViewSize,
      subviews: Subviews,
      cache: inout ()
    ) -> CGSize {
      subviews.first?.sizeThatFits(cappedProposal(proposal)) ?? .zero
    }

    func placeSubviews(
      in bounds: CGRect,
      proposal: ProposedViewSize,
      subviews: Subviews,
      cache: inout ()
    ) {
      subviews.first?.place(at: bounds.origin, proposal: cappedProposal(proposal))
    }

    private func cappedProposal(_ proposal: ProposedViewSize) -> ProposedViewSize {
      guard reservesSubtitleSpace, let height = proposal.height, height.isFinite else {
        return proposal
      }
      let maxPlayerHeight = max(height - minimumSubtitleHeight, height * minimumPlayerShare)
      return ProposedViewSize(width: proposal.width, height: maxPlayerHeight)
    }
  }

  // MARK: - TranscriptionProgressSheet

  struct TranscriptionProgressSheet: View {
    let transcriptionState: TranscriptionService.TranscriptionState
    let onStart: () -> Void
    let onDismiss: () -> Void

    var body: some View {
      VStack(spacing: 24) {
        // Title
        Text("Transcribe Audio")
          .font(.headline)

        // State-based content
        Group {
          switch transcriptionState {
          case .idle:
            VStack(spacing: 16) {
              Image(systemName: "waveform.badge.mic")
                .font(.system(size: 48))
                .foregroundStyle(.blue)

              Text(
                "Convert video audio to subtitles using Apple's Speech Recognition."
              )
              .font(.subheadline)
              .foregroundStyle(.secondary)
              .multilineTextAlignment(.center)

              Button {
                onStart()
              } label: {
                Text("Start Transcription")
                  .frame(maxWidth: .infinity)
              }
              .buttonStyle(.borderedProminent)
              .padding(.horizontal)
            }

          case .preparingAssets:
            VStack(spacing: 16) {
              ProgressView()
                .scaleEffect(1.5)

              Text("Preparing speech recognition model...")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }

          case .transcribing(let progress):
            VStack(spacing: 16) {
              ProgressView(value: progress) {
                Text("Transcribing...")
              } currentValueLabel: {
                Text("\(Int(progress * 100))%")
                  .font(.caption)
                  .foregroundStyle(.secondary)
              }

              Text("Processing audio...")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }

          case .completed:
            VStack(spacing: 16) {
              Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.green)

              Text("Transcription completed successfully!")
                .font(.subheadline)
                .foregroundStyle(.secondary)

              Button {
                onDismiss()
              } label: {
                Text("Done")
                  .frame(maxWidth: .infinity)
              }
              .buttonStyle(.borderedProminent)
              .padding(.horizontal)
            }

          case .failed(let message):
            VStack(spacing: 16) {
              Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.orange)

              Text("Transcription failed")
                .font(.headline)

              Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

              Button {
                onDismiss()
              } label: {
                Text("Close")
                  .frame(maxWidth: .infinity)
              }
              .buttonStyle(.bordered)
              .padding(.horizontal)
            }
          }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .padding()
    }
  }

  // MARK: - DownloadButton

  struct DownloadButton: View {
    enum State: Equatable {
      case idle
      case pending
      case downloading(Double)
      case completed
      case failed
    }

    let state: State
    let onTap: () -> Void

    var body: some View {
      Button(action: onTap) {
        buttonContent
      }
    }

    @ViewBuilder
    private var buttonContent: some View {
      switch state {
      case .idle:
        Label("Download", systemImage: "arrow.down.circle")

      case .pending:
        Label {
          Text("Pending")
        } icon: {
          ProgressView()
            .scaleEffect(0.8)
        }

      case .downloading(let progress):
        Label {
          Text("\(Int(progress * 100))%")
        } icon: {
          ZStack {
            Circle()
              .stroke(Color.gray.opacity(0.3), lineWidth: 2)
            Circle()
              .trim(from: 0, to: progress)
              .stroke(
                Color.blue,
                style: StrokeStyle(lineWidth: 2, lineCap: .round)
              )
              .rotationEffect(.degrees(-90))
          }
          .frame(width: 18, height: 18)
        }

      case .completed:
        Label("Downloaded", systemImage: "checkmark.circle.fill")

      case .failed:
        Label("Retry", systemImage: "exclamationmark.circle")
      }
    }
  }
}

// MARK: - On-Device Transcribe Button

/// Toolbar button that shows on-device transcription state
private struct OnDeviceTranscribeButton: View {
  let phase: OnDeviceTranscribeViewModel.Phase
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Group {
        switch phase {
        case .idle:
          Image(systemName: "waveform.badge.mic")
            .font(.system(size: 16))
        case .completed:
          Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 18))
            .foregroundStyle(.green)
        case .fetchingStreams:
          ProgressView()
            .controlSize(.small)
        case .downloading(let progress):
          CircularProgressView(progress: progress, systemImage: "arrow.down")
        case .transcribing(let progress):
          CircularProgressView(progress: progress, systemImage: "waveform")
        case .failed:
          Image(systemName: "exclamationmark.triangle.fill")
            .font(.system(size: 18))
            .foregroundStyle(.orange)
        }
      }
      .frame(width: 32, height: 32)
    }
    .disabled(phase.isProcessing)
  }
}

/// Circular progress indicator with icon
private struct CircularProgressView: View {
  let progress: Double
  let systemImage: String

  var body: some View {
    ZStack {
      Circle()
        .stroke(Color.secondary.opacity(0.3), lineWidth: 2)
      Circle()
        .trim(from: 0, to: progress)
        .stroke(Color.blue, style: StrokeStyle(lineWidth: 2, lineCap: .round))
        .rotationEffect(.degrees(-90))
        .animation(.linear(duration: 0.1), value: progress)
      Image(systemName: systemImage)
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.blue)
    }
    .frame(width: 22, height: 22)
  }
}

// MARK: - Playback Source

enum PlaybackSource {
  case youtube
  case local

  var displayName: String {
    switch self {
    case .youtube: return "YouTube"
    case .local: return "Local"
    }
  }
}

#Preview {
  let library = try! VerseLibraryRuntime(
      rootURL: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString),
      inMemory: true, syncEnabled: false
    )
    let container = library.modelContainer
  let downloadManager = DownloadManager(modelContainer: container)
  let historyService = VideoItemService(
    content: library.content,
    downloadManager: downloadManager
  )

  let item = VideoItem(
    videoID: "oRc4sndVaWo",
    url: "https://www.youtube.com/watch?v=oRc4sndVaWo",
    title: "Preview Video"
  )

  return NavigationStack {
    PlayerView(videoItem: item)
  }
  .modelContainer(container)
  .environment(downloadManager)
  .environment(TranscriptionService())
  .environment(historyService)
}
