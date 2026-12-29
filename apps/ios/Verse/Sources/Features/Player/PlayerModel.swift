import VerseLibrary
//
//  PlayerModel.swift
//  YouTubeSubtitle
//
//  Created by Hiroshi Kimura on 2025/12/04.
//

import Algorithms
import Foundation
import SwiftUI

// MARK: - SeekSeconds (shared)

enum SeekSeconds: Double, CaseIterable, Codable {
  case s3 = 3
  case s5 = 5
  case s10 = 10
  case s15 = 15
  case s30 = 30

  var displayName: String {
    "\(Int(rawValue)) seconds"
  }
}

// MARK: - BackwardSeekMode

enum BackwardSeekMode: Hashable, Codable {
  case seconds(SeekSeconds)
  case subtitle(Subtitle)

  enum Subtitle: String, CaseIterable, Codable {
    case current = "current"
    case skip = "skip"

    var displayName: String {
      switch self {
      case .current: return "Subtitle"
      case .skip: return "Subtitle (Skip)"
      }
    }
  }

  var displayName: String {
    switch self {
    case .seconds(let s): return s.displayName
    case .subtitle(let s): return s.displayName
    }
  }

  var interval: Double? {
    switch self {
    case .seconds(let s): return s.rawValue
    case .subtitle: return nil
    }
  }

  static var allCases: [BackwardSeekMode] {
    SeekSeconds.allCases.map { .seconds($0) } + Subtitle.allCases.map { .subtitle($0) }
  }
}

// MARK: - BackwardSeekMode + RawRepresentable

extension BackwardSeekMode: RawRepresentable {
  init?(rawValue: String) {
    let parts = rawValue.split(separator: ":")
    guard parts.count == 2 else { return nil }

    let type = String(parts[0])
    let value = String(parts[1])

    switch type {
    case "seconds":
      guard let doubleValue = Double(value),
            let seconds = SeekSeconds(rawValue: doubleValue) else { return nil }
      self = .seconds(seconds)
    case "subtitle":
      guard let subtitle = Subtitle(rawValue: value) else { return nil }
      self = .subtitle(subtitle)
    default:
      return nil
    }
  }

  var rawValue: String {
    switch self {
    case .seconds(let s):
      return "seconds:\(Int(s.rawValue))"
    case .subtitle(let s):
      return "subtitle:\(s.rawValue)"
    }
  }
}

// MARK: - ForwardSeekMode

enum ForwardSeekMode: Hashable, Codable {
  case seconds(SeekSeconds)
  case subtitle  // Forward only has one subtitle mode (next)

  var displayName: String {
    switch self {
    case .seconds(let s): return s.displayName
    case .subtitle: return "Subtitle"
    }
  }

  var interval: Double? {
    switch self {
    case .seconds(let s): return s.rawValue
    case .subtitle: return nil
    }
  }

  static var allCases: [ForwardSeekMode] {
    SeekSeconds.allCases.map { .seconds($0) } + [.subtitle]
  }
}

// MARK: - ForwardSeekMode + RawRepresentable

extension ForwardSeekMode: RawRepresentable {
  init?(rawValue: String) {
    let parts = rawValue.split(separator: ":")
    guard parts.count == 2 else { return nil }

    let type = String(parts[0])
    let value = String(parts[1])

    switch type {
    case "seconds":
      guard let doubleValue = Double(value),
            let seconds = SeekSeconds(rawValue: doubleValue) else { return nil }
      self = .seconds(seconds)
    case "subtitle":
      self = .subtitle
    default:
      return nil
    }
  }

  var rawValue: String {
    switch self {
    case .seconds(let s):
      return "seconds:\(Int(s.rawValue))"
    case .subtitle:
      return "subtitle:next"
    }
  }
}

// MARK: - PlaybackPreferences

/// Storage keys and defaults for the user-configurable playback buttons.
///
/// The keyboard commands read the inner seek pair so a shortcut always jumps
/// the same way as the button next to Play.
enum PlaybackPreferences {
  static let outerBackwardSeekModeKey = "backward2SeekMode"
  static let innerBackwardSeekModeKey = "backward1SeekMode"
  static let innerForwardSeekModeKey = "forward1SeekMode"
  static let outerForwardSeekModeKey = "forward2SeekMode"
  static let stepModeKey = "isStepModeEnabled"

  static let outerBackwardSeekMode: BackwardSeekMode = .subtitle(.skip)
  static let innerBackwardSeekMode: BackwardSeekMode = .seconds(.s3)
  static let innerForwardSeekMode: ForwardSeekMode = .seconds(.s3)
  static let outerForwardSeekMode: ForwardSeekMode = .subtitle
}

// MARK: - CurrentTime

/// Observable wrapper for current playback time.
/// By wrapping the time value in an @Observable class, only views that actually
/// read `.value` will re-render when the time updates (every ~100ms).
/// Intermediate views that just pass the reference won't re-render.
@Observable
final class CurrentTime: @unchecked Sendable {
  var value: Double = 0
}

// MARK: - StepModeStopState

/// Tracks the subtitle boundary most recently consumed by Step Mode.
///
/// The consumed boundary prevents an immediate second pause when playback resumes
/// without moving the timeline. Seeking to a point before that boundary re-arms
/// it so the same subtitle cue can be practiced repeatedly.
nonisolated struct StepModeStopState {
  private struct ConsumedBoundary {
    let cueID: Subtitle.Cue.ID
    let endTime: Double
  }

  private var consumedBoundary: ConsumedBoundary?

  /// Returns whether Step Mode may stop at the cue's end boundary.
  func isStopEligible(for cue: Subtitle.Cue) -> Bool {
    cue.id != consumedBoundary?.cueID
  }

  /// Marks a cue's end boundary as consumed after Step Mode pauses there.
  mutating func recordStop(at cue: Subtitle.Cue) {
    consumedBoundary = ConsumedBoundary(
      cueID: cue.id,
      endTime: cue.endTime
    )
  }

  /// Re-arms a consumed boundary when a seek moves playback before it.
  mutating func handleSeek(to time: Double) {
    guard let consumedBoundary, time < consumedBoundary.endTime else { return }
    self.consumedBoundary = nil
  }

  /// Clears a consumed boundary after the subtitle cue sequence changes.
  mutating func reset() {
    consumedBoundary = nil
  }
}

// MARK: - PlayerModel

/// Observable model for PlayerView that holds frequently updated playback state
/// and manages the PlayerController.
/// This separates mutable playback state and control logic from the view to improve
/// performance and enable better state management.
@Observable
@MainActor
final class PlayerModel {

  // MARK: - Playback State

  /// Current playback position in seconds.
  /// Wrapped in @Observable class to prevent intermediate view re-renders.
  let currentTime = CurrentTime()

  /// Whether the video is currently playing
  private(set) var isPlaying: Bool = false

  // MARK: - Video Info

  /// Total duration of the video in seconds
  var duration: Double = 0

  // MARK: - Playback Rate

  /// Current playback speed (1.0 = normal)
  var playbackRate: Double = 1.0

  // MARK: - Slider/Seeking State

  /// Whether the user is currently dragging the slider
  var isDraggingSlider: Bool = false

  /// The time position while dragging
  var dragTime: Double = 0

  // MARK: - Repeat (A-B Loop) State

  /// Start time for A-B repeat
  var repeatStartTime: Double? {
    didSet { updateLocalRepeatEnd() }
  }

  /// End time for A-B repeat
  var repeatEndTime: Double? {
    didSet { updateLocalRepeatEnd() }
  }

  // MARK: - Loop State

  /// Whether looping is enabled.
  /// When repeat points are set, loops within the A-B range.
  /// When no repeat points, loops the entire video.
  var isLoopingEnabled: Bool = true

  // MARK: - Subtitle State

  /// Current subtitle cues for subtitle-based seeking
  var cues: [Subtitle.Cue] = [] {
    didSet {
      guard cues != oldValue else { return }
      stepModeStopState.reset()
    }
  }

  // MARK: - Step Mode State

  /// Step mode - stops at each subtitle cue's end time
  var isStepModeEnabled: Bool = false

  /// Tracks whether the most recently reached cue boundary is still consumed.
  private var stepModeStopState = StepModeStopState()

  // MARK: - Controller State

  /// The player controller (YouTube or local)
  private(set) var controller: PlayerController?

  /// A user-facing reason why the selected media could not be loaded.
  private(set) var loadErrorMessage: String?

  /// Task for tracking playback time
  private var trackingTask: Task<Void, Never>?

  /// Task for committing the final seek bar position to the player
  private var sliderSeekTask: Task<Void, Never>?

  /// Whether the final seek bar position is currently being applied
  private var isApplyingSliderSeek: Bool = false

  /// Current playback source
  private(set) var playbackSource: PlaybackSource = .youtube

  /// Local video file URL (when downloaded)
  var localFileURL: URL?

  // MARK: - Now Playing (local playback)

  /// System Now Playing integration (Lock Screen / Control Center), active
  /// only during local playback where background audio continues.
  private let nowPlayingSession = NowPlayingSession()

  /// Metadata for the system player UI, captured from the loaded video item.
  private var nowPlayingMetadata: NowPlayingSession.Metadata?

  /// Whether the controller is ready (including priming for YouTube)
  var isControllerReady: Bool {
    controller?.isReady ?? false
  }

  // MARK: - Computed Properties

  /// The time to display (drag time when dragging, otherwise current time)
  var displayTime: Double {
    isDraggingSlider ? dragTime : currentTime.value
  }

  /// Whether A-B repeat is possible (both points are set)
  var canRepeat: Bool {
    repeatStartTime != nil && repeatEndTime != nil
  }

  // MARK: - Methods

  /// Sets the A point for repeat to current time
  func setRepeatStartToCurrent() {
    repeatStartTime = currentTime.value
  }

  /// Sets the B point for repeat to current time
  func setRepeatEndToCurrent() {
    repeatEndTime = currentTime.value
  }

  /// Clears all repeat points
  func clearRepeat() {
    repeatStartTime = nil
    repeatEndTime = nil
  }

  /// Clears the repeat start point
  func clearRepeatStart() {
    repeatStartTime = nil
  }

  /// Clears the repeat end point
  func clearRepeatEnd() {
    repeatEndTime = nil
  }

  private var repeatRange: Range<Double>? {
    guard let start = repeatStartTime, let end = repeatEndTime,
      start >= 0, start < end, end.isFinite, duration <= 0 || start < duration
    else { return nil }
    return start..<end
  }

  private func updateLocalRepeatEnd() {
    guard case .local(let local) = controller else { return }
    if let range = repeatRange, range.upperBound < duration {
      local.setRepeatEnd(range.upperBound)
    } else {
      local.setRepeatEnd(nil)
    }
  }

  enum BoundaryAction: Equatable {
    case replay(from: Double)
    case returnAndPause(at: Double)
    case pauseForStep(Subtitle.Cue)
  }

  /// A complete range owns B even when it coincides with the last media sample.
  func boundaryAction(ended: Bool, playing: Bool) -> BoundaryAction? {
    guard ended || playing else { return nil }
    if let range = repeatRange, ended || currentTime.value >= range.upperBound {
      return isLoopingEnabled ? .replay(from: range.lowerBound) : .returnAndPause(at: range.lowerBound)
    }
    if let cue = checkStepModeStop() { return .pauseForStep(cue) }
    return ended && isLoopingEnabled ? .replay(from: 0) : nil
  }

  // MARK: - Step Mode

  /// Checks if playback should stop at current cue's end time (step mode).
  /// Returns the cue to stop at, nil otherwise.
  func checkStepModeStop() -> Subtitle.Cue? {
    guard isStepModeEnabled, !cues.isEmpty else { return nil }

    let currentTimeValue = currentTime.value

    // Find cue whose end time we've reached
    for cue in cues {
      if currentTimeValue >= cue.endTime &&
        currentTimeValue < cue.endTime + 0.15 &&
        stepModeStopState.isStopEligible(for: cue) {
        return cue
      }
    }
    return nil
  }

  /// Toggles loop playback
  func toggleLoop() {
    isLoopingEnabled.toggle()
  }

  // MARK: - Subtitle-based Seeking

  /// Returns the index of the current subtitle cue using binary search.
  /// "Current" means the most recently started subtitle before or at currentTime.
  /// This handles overlapping subtitles correctly by using startTime-based logic.
  /// - Returns: Index of the current cue, or nil if no subtitle has started yet
  func currentCueIndex() -> Int? {
    guard !cues.isEmpty else { return nil }

    // Binary search using swift-algorithms' partitioningIndex
    // Find the first cue whose startTime > currentTime
    let index = cues.partitioningIndex { $0.startTime > currentTime.value }

    // The cue before that (index - 1) is the "current" one
    return index > 0 ? index - 1 : nil
  }

  /// Returns the ID of the current subtitle cue.
  /// Uses the same logic as currentCueIndex() for consistency with scroll highlighting.
  var currentCueID: Subtitle.Cue.ID? {
    guard let index = currentCueIndex() else { return nil }
    return cues[index].id
  }

  /// Returns the start time of the current subtitle (Type A behavior).
  /// Always returns the start of the most recently started subtitle.
  /// - Returns: Start time of the current cue, or nil if no subtitle has started yet
  func previousSubtitleTime() -> Double? {
    guard let index = currentCueIndex() else { return nil }
    return cues[index].startTime
  }

  /// Returns the start time of the next subtitle cue relative to current time.
  /// - Returns: Start time of the next cue, or nil if at the end
  func nextSubtitleTime() -> Double? {
    guard !cues.isEmpty else { return nil }

    // Find the first cue that starts after current time
    return cues.first(where: { $0.startTime > currentTime.value })?.startTime
  }

  /// Returns the start time of the current subtitle cue.
  /// - Returns: Start time of the current cue, or nil if no matching cue
  func currentSubtitleTime() -> Double? {
    guard !cues.isEmpty else { return nil }

    // Find the cue that contains current time
    return cues.first(where: {
      $0.startTime <= currentTime.value && currentTime.value < $0.endTime
    })?.startTime
  }

  /// Returns the start time for skip-backward behavior (Type B).
  /// Always goes to the PREVIOUS subtitle (one step back from current).
  /// Uses the same currentCueIndex() logic for consistency.
  /// This enables repeated presses to navigate backward through subtitles.
  /// - Returns: Start time of the previous subtitle, or nil if at the beginning
  func previousSubtitleTimeSkip() -> Double? {
    guard let currentIndex = currentCueIndex(), currentIndex > 0 else { return nil }
    return cues[currentIndex - 1].startTime
  }

  /// Returns the start time of the next subtitle cue (skip mode).
  /// Same behavior as nextSubtitleTime() - always goes to next cue.
  /// - Returns: Start time of the next cue, or nil if at the end
  func nextSubtitleTimeSkip() -> Double? {
    return nextSubtitleTime()
  }

  // MARK: - Controller Lifecycle

  /// Loads the video and initializes the appropriate controller
  func loadVideo(videoItem: VideoItem) {
    // Prevent multiple loads
    guard controller == nil, loadErrorMessage == nil else { return }

    nowPlayingMetadata = NowPlayingSession.Metadata(
      title: videoItem.title ?? "Verse",
      artist: videoItem.author,
      isAudioOnly: videoItem.isAudioOnly,
      thumbnailURL: videoItem.thumbnailURL.flatMap(URL.init(string:))
    )

    if videoItem.source == .importedFile {
      guard let fileURL = videoItem.downloadedFileURL,
            FileManager.default.fileExists(atPath: fileURL.path) else {
        loadErrorMessage = "The imported file is no longer available."
        return
      }

      localFileURL = fileURL
      controller = .local(LocalVideoPlayerController(url: fileURL))
      playbackSource = .local
    } else if videoItem.isDownloaded,
       let fileURL = videoItem.downloadedFileURL {
      // Use a downloaded YouTube file for local playback when available.
      // Store local file URL for later switching
      localFileURL = fileURL
      // Use local file playback by default when available
      controller = .local(LocalVideoPlayerController(url: fileURL))
      playbackSource = .local
    } else {
      // Use YouTube playback
      controller = .youtube(YouTubeVideoPlayerController(videoID: videoItem.videoID.rawValue))
      playbackSource = .youtube
    }

    switch playbackSource {
    case .local:
      startLocalPlaybackSession()
    case .youtube:
      break
    }

    startTrackingTime()
  }

  /// Cleans up resources when the view disappears
  func cleanup() {
    trackingTask?.cancel()
    trackingTask = nil
    cancelPendingSliderSeek()
    nowPlayingSession.end()

    // Releasing the exclusive audio session lets other apps' audio resume
    // (notifyOthersOnDeactivation). YouTube playback keeps the shared mixed
    // session untouched, as before.
    let releasesAudioSession: Bool = {
      switch playbackSource {
      case .local: return true
      case .youtube: return false
      }
    }()

    if let controller {
      Task {
        await controller.pause()
        if releasesAudioSession {
          AudioSessionManager.shared.deactivate()
        }
      }
    }
  }

  // MARK: - Now Playing / Background Audio

  /// Starts system integration for local playback: takes over the audio
  /// session so audio continues when the app moves to the background, and
  /// publishes Lock Screen / Control Center playback controls.
  private func startLocalPlaybackSession() {
    AudioSessionManager.shared.activate(mode: .exclusivePlayback)

    guard let metadata = nowPlayingMetadata else { return }

    nowPlayingSession.begin(
      metadata: metadata,
      handlers: .init(
        onPlay: { [weak self] in
          self?.resumePlaybackFromRemoteCommand()
        },
        onPause: { [weak self] in
          self?.pausePlaybackFromRemoteCommand()
        },
        onTogglePlayPause: { [weak self] in
          self?.togglePlayPauseFromRemoteCommand()
        },
        onSkipBackward: { [weak self] interval in
          self?.seekBackward(interval: interval)
        },
        onSkipForward: { [weak self] interval in
          self?.seekForward(interval: interval)
        },
        onSeek: { [weak self] time in
          self?.seek(to: time)
        }
      )
    )
  }

  /// Resumes playback in response to a system remote command.
  ///
  /// Updates the Now Playing state directly instead of relying on the polling
  /// loop — in the background the app may be suspended right after handling
  /// the command, before the next polling tick runs.
  private func resumePlaybackFromRemoteCommand() {
    guard let controller else { return }
    Task {
      await controller.play()
      isPlaying = controller.isPlaying
      await refreshNowPlayingPlaybackState()
    }
  }

  /// Pauses playback in response to a system remote command.
  private func pausePlaybackFromRemoteCommand() {
    guard let controller else { return }
    Task {
      await controller.pause()
      isPlaying = controller.isPlaying
      await refreshNowPlayingPlaybackState()
    }
  }

  private func togglePlayPauseFromRemoteCommand() {
    guard let controller else { return }
    if controller.isPlaying {
      pausePlaybackFromRemoteCommand()
    } else {
      resumePlaybackFromRemoteCommand()
    }
  }

  /// Pushes current timing to the system player UI. The system interpolates
  /// elapsed time from the rate, so this only needs to run on discontinuities
  /// (play / pause / seek / rate change) — not every polling tick.
  private func refreshNowPlayingPlaybackState() async {
    guard nowPlayingSession.isActive, let controller else { return }
    let elapsed = await controller.currentTime
    nowPlayingSession.updatePlayback(
      duration: duration,
      elapsedTime: elapsed,
      rate: controller.isPlaying ? playbackRate : 0
    )
  }

  // MARK: - Playback Control

  /// Updates the timeline preview while the user is dragging the seek bar.
  func previewSliderSeek(to time: Double) {
    dragTime = clampedPlaybackTime(time)
    isDraggingSlider = true
  }

  /// Commits the seek bar position to the underlying player once dragging ends.
  func commitSliderSeek(to time: Double) {
    dragTime = clampedPlaybackTime(time)
    isDraggingSlider = false
    seek(to: dragTime)
  }

  /// Seeks to the specified time.
  ///
  /// Updates `currentTime` optimistically so time-derived UI (current cue
  /// highlight, tracking auto-scroll) responds immediately instead of waiting
  /// for the next polling cycle. `isApplyingSliderSeek` keeps the polling loop
  /// from writing back a stale pre-seek time while the controller is still
  /// seeking.
  func seek(to time: Double) {
    guard let controller else { return }

    let seekTime = clampedPlaybackTime(time)
    stepModeStopState.handleSeek(to: seekTime)
    currentTime.value = seekTime
    isApplyingSliderSeek = true

    sliderSeekTask?.cancel()
    sliderSeekTask = Task { [weak self] in
      await controller.seek(to: seekTime)
      guard !Task.isCancelled else { return }

      await MainActor.run {
        guard let self else { return }
        self.currentTime.value = seekTime
        self.isApplyingSliderSeek = false
        self.sliderSeekTask = nil
      }
      await self?.refreshNowPlayingPlaybackState()
    }
  }


  /// Seeks backward by the specified interval
  func seekBackward(interval: Double) {
    guard let controller else { return }
    Task {
      let currentSeconds = await controller.currentTime
      seek(to: max(0, currentSeconds - interval))
    }
  }


  /// Seeks forward by the specified interval
  func seekForward(interval: Double) {
    guard let controller else { return }
    Task {
      let currentSeconds = await controller.currentTime
      seek(to: currentSeconds + interval)
    }
  }

  /// Seeks to the previous subtitle
  func seekToPreviousSubtitle() {
    if let previousTime = previousSubtitleTime() {
      seek(to: previousTime)
    }
  }

  /// Seeks to the next subtitle
  func seekToNextSubtitle() {
    if let nextTime = nextSubtitleTime() {
      seek(to: nextTime)
    }
  }

  /// Seeks to the previous subtitle (skip mode - always skip current)
  func seekToPreviousSubtitleSkip() {
    if let previousTime = previousSubtitleTimeSkip() {
      seek(to: previousTime)
    }
  }

  /// Seeks to the next subtitle (skip mode)
  func seekToNextSubtitleSkip() {
    if let nextTime = nextSubtitleTimeSkip() {
      seek(to: nextTime)
    }
  }

  /// Seeks backward based on the specified mode
  func backward(how mode: BackwardSeekMode) {
    switch mode {
    case .seconds(let s):
      seekBackward(interval: s.rawValue)
    case .subtitle(.current):
      seekToPreviousSubtitle()
    case .subtitle(.skip):
      seekToPreviousSubtitleSkip()
    }
  }

  /// Seeks forward based on the specified mode
  func forward(how mode: ForwardSeekMode) {
    switch mode {
    case .seconds(let s):
      seekForward(interval: s.rawValue)
    case .subtitle:
      seekToNextSubtitle()
    }
  }

  /// Toggles play/pause
  func togglePlayPause() {
    guard let controller else { return }
    Task {
      if controller.isPlaying {
        await controller.pause()
      } else {
        await controller.play()
      }
    }
  }

  /// Playback speeds offered by the speed menu and the speed shortcuts.
  static let availablePlaybackRates: [Double] = [
    0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0,
  ]

  /// Steps to the next faster offered speed; does nothing at the fastest.
  func increasePlaybackRate() {
    guard
      let rate = Self.availablePlaybackRates.first(where: { $0 > playbackRate })
    else { return }
    setPlaybackRate(rate)
  }

  /// Steps to the next slower offered speed; does nothing at the slowest.
  func decreasePlaybackRate() {
    guard
      let rate = Self.availablePlaybackRates.last(where: { $0 < playbackRate })
    else { return }
    setPlaybackRate(rate)
  }

  /// Sets the playback rate
  func setPlaybackRate(_ rate: Double) {
    guard let controller else { return }
    Task {
      await controller.setPlaybackRate(rate)
      playbackRate = rate
      await refreshNowPlayingPlaybackState()
    }
  }

  // MARK: - Source Switching

  /// Switches playback source between YouTube and local
  func switchPlaybackSource(to source: PlaybackSource) {
    guard source != playbackSource else { return }

    // Cancel existing tracking task
    trackingTask?.cancel()
    cancelPendingSliderSeek()

    // Stop current player before switching
    if let currentController = controller {
      Task {
        await currentController.pause()
      }
    }

    // Create new controller based on source
    switch source {
    case .youtube:
      // Need videoID for this - caller should ensure this is valid
      // For now, we'll log an error if localFileURL is used to infer videoID
      break
    case .local:
      guard let fileURL = localFileURL else { return }
      controller = .local(LocalVideoPlayerController(url: fileURL))
    }

    playbackSource = source

    switch source {
    case .youtube:
      nowPlayingSession.end()
    case .local:
      startLocalPlaybackSession()
    }

    // Start new time tracking
    startTrackingTime()
  }

  /// Switches to YouTube playback with the given video ID
  func switchToYouTube(videoID: String) {
    guard playbackSource != .youtube else { return }

    trackingTask?.cancel()
    cancelPendingSliderSeek()
    nowPlayingSession.end()

    if let currentController = controller {
      Task {
        await currentController.pause()
      }
    }

    controller = .youtube(YouTubeVideoPlayerController(videoID: videoID))
    playbackSource = .youtube
    startTrackingTime()
  }

  /// Switches to local playback
  func switchToLocal() {
    guard playbackSource != .local, let fileURL = localFileURL else { return }

    trackingTask?.cancel()
    cancelPendingSliderSeek()

    if let currentController = controller {
      Task {
        await currentController.pause()
      }
    }

    controller = .local(LocalVideoPlayerController(url: fileURL))
    playbackSource = .local
    startLocalPlaybackSession()
    startTrackingTime()
  }

  // MARK: - Scene Phase Handling

  /// Handles scene phase changes (background/foreground)
  func handleScenePhaseChange(to newPhase: ScenePhase) {
    guard let controller else { return }

    if newPhase == .background, playbackSource == .youtube {
      Task {
        await controller.pause()
        isPlaying = false
      }
    }
  }

  // MARK: - Private Methods

  private func clampedPlaybackTime(_ time: Double) -> Double {
    guard duration > 0 else {
      return max(0, time)
    }
    return min(max(0, time), duration)
  }

  private func cancelPendingSliderSeek() {
    sliderSeekTask?.cancel()
    sliderSeekTask = nil
    isApplyingSliderSeek = false
    isDraggingSlider = false
  }

  private func startTrackingTime() {
    // Cancel any existing tracking task
    trackingTask?.cancel()

    trackingTask = Task { [weak self] in
      guard let self else { return }

      // Wait for controller to be ready (priming complete for YouTube)
      while !Task.isCancelled {
        if self.controller?.isReady == true {
          break
        }
        try? await Task.sleep(for: .milliseconds(50))
      }

      guard !Task.isCancelled else { return }

      if let controller = self.controller {
        let videoDuration = await controller.duration
        self.duration = videoDuration
        self.updateLocalRepeatEnd()
        await self.refreshNowPlayingPlaybackState()
      }

      // Main tracking loop
      while !Task.isCancelled {
        if let controller = self.controller {
          let timeValue = await controller.currentTime
          if !self.isDraggingSlider && !self.isApplyingSliderSeek {
            self.currentTime.value = timeValue
          }
          let isPlayingNow = controller.isPlaying
          if isPlayingNow != self.isPlaying {
            self.isPlaying = isPlayingNow
            // Play/pause happened outside our control paths (e.g. system
            // video controls, interruptions) — keep the Lock Screen in sync.
            await self.refreshNowPlayingPlaybackState()
          }
        }

        if !self.isDraggingSlider, !self.isApplyingSliderSeek, !Task.isCancelled,
          let controller = self.controller
        {
          let ended = controller.consumePlaybackEnd()
          if let action = self.boundaryAction(ended: ended, playing: controller.isPlaying) {
            switch action {
            case .replay(let start):
              self.stepModeStopState.handleSeek(to: start)
              await controller.seek(to: start)
              guard !Task.isCancelled else { return }
              if ended, self.isLoopingEnabled, !self.isApplyingSliderSeek, !self.isDraggingSlider {
                await controller.play()
              }
            case .returnAndPause(let start):
              await controller.pause()
              self.stepModeStopState.handleSeek(to: start)
              await controller.seek(to: start)
            case .pauseForStep(let cue):
              self.stepModeStopState.recordStop(at: cue)
              await controller.pause()
            }
            self.isPlaying = controller.isPlaying
            await self.refreshNowPlayingPlaybackState()
          }
        }

        try? await Task.sleep(for: .milliseconds(100))
      }
    }
  }
}
