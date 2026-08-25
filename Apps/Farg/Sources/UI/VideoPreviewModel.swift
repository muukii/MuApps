//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AVFoundation
import BrightroomParametric
import FargMotionBlur
import Foundation

/// Whether the visible preview represents the editor's latest render recipe.
///
/// A stale player item may remain allocated while its replacement is prepared,
/// but the UI displays video only in `ready` so raw or previously processed
/// frames are never presented as the current result.
enum VideoPreviewRenderState: Equatable {
  case empty
  case preparing
  case ready
  case failed(String)

  var errorMessage: String? {
    guard case .failed(let message) = self else { return nil }
    return message
  }
}

/// Identifies how narrowly the editor may update an existing Preview recipe.
///
/// Motion-blur-only and parametric-document edits can preserve both the current
/// video composition and player item when only live frame parameters changed.
enum VideoPreviewRecipeChange: Equatable, Sendable {
  case complete
  case motionBlur
  case parametricDocument
}

/// Owns the preview `AVPlayer` and rebuilds it from the same complete render
/// recipe used for export, including any temporal composition asset.
@MainActor
@Observable
final class VideoPreviewModel {

  /// The latest authored recipe paired with the source it applies to.
  ///
  /// Recipe changes can reprepare this request without asking `EditorView`
  /// to rebuild editing state or resetting the playhead through `load(_:)`.
  private struct DesiredRenderRequest {
    let recipe: FargVideoRenderRecipe
    let source: VideoSource
    let colorInfo: VideoColorInfo
  }

  /// Source-owned runtime state reused by every Preview presentation mode.
  ///
  /// The three-track asset is independent of editor layout, LUT, enablement,
  /// Strength, and parametric features. The strength source and installed
  /// document source expose only changes that are safe for the current
  /// composition to consume live.
  private struct TemporalPreviewState {
    let sourceID: VideoSource.ID
    let source: PreparedMotionBlurSource
    let strength: MotionBlurStrengthSource
    var document: ParametricDocumentSource
  }

  let player = AVPlayer()

  #if targetEnvironment(simulator)
    /// Current-frame renderer used only where iOS 27 Simulator playback rejects
    /// every `AVPlayerItem.videoComposition` configuration.
    let simulatorPreviewRenderer = SimulatorVideoPreviewRenderer()
  #endif

  /// The fixed source frame used by visible editor LUT thumbnails.
  private(set) var lutPreviewSource: LUTPreviewSourceImage?

  /// Whether playback is active or waiting for enough media to continue.
  private(set) var isPlaying = false

  /// Whether audio from the editor preview is currently suppressed.
  ///
  /// This state belongs to the player rather than an individual player item, so
  /// replacing a prepared preview does not unexpectedly restore its audio.
  private(set) var isMuted = true

  /// The current playback position in seconds.
  private(set) var playbackTime: TimeInterval = 0

  /// The loaded video's duration in seconds.
  private(set) var playbackDuration: TimeInterval = 0

  /// The normalized playback position used by the editor timeline.
  var playbackProgress: Double {
    guard playbackDuration > 0 else { return 0 }
    return min(max(playbackTime / playbackDuration, 0), 1)
  }

  /// The display-oriented ratio used while an item or composition is replaced.
  ///
  /// Keeping this outside `AVPlayerItem` prevents a transient 16:9 fallback
  /// while a portrait source's prepared composition is being installed.
  private(set) var presentationAspectRatio: CGFloat = 16 / 9

  /// The relationship between the desired recipe and the installed player item.
  private(set) var renderState: VideoPreviewRenderState = .empty

  /// The latest asynchronous composition preparation or playback failure.
  var renderingErrorMessage: String? {
    renderState.errorMessage
  }

  private var loadedSource: VideoSource?
  private var desiredRenderRequest: DesiredRenderRequest?
  private var temporalPreviewState: TemporalPreviewState?
  private var preparingTemporalSourceID: VideoSource.ID?
  private var sourcePreparationTask: Task<Void, Never>?
  private var sourceGeneration: UInt = 0
  private var itemGeneration: UInt = 0
  private var frameCaptureTask: Task<Void, Never>?
  private var lastScheduledFrameTime: CMTime?
  private var isPlaybackRequested = false
  private var replacementSeekGeneration: UInt?
  private var pendingCompositionAfterReplacementSeek: PreparedFargVideoRender?
  private var isSeeking = false
  private var shouldResumePlaybackAfterSeeking = false
  private var preservedPlaybackPosition: CMTime?
  private var isRenderingSuspended = false
  #if targetEnvironment(simulator)
    private var simulatorPreviewSource: SimulatorVideoPreviewSource?
    private var simulatorPreviewSourceID: VideoSource.ID?
    private var preparingSimulatorSourceID: VideoSource.ID?
  #endif
  // Mutated only on the main actor; read in the nonisolated deinit after the
  // last reference is gone, so unsynchronized access is safe.
  @ObservationIgnored
  nonisolated(unsafe) private var endObserver: (any NSObjectProtocol)?
  @ObservationIgnored
  nonisolated(unsafe) private var timeObserver: Any?
  @ObservationIgnored
  nonisolated(unsafe) private var playbackStatusObserver: NSKeyValueObservation?
  @ObservationIgnored
  nonisolated(unsafe) private var itemStatusObserver: NSKeyValueObservation?
  @ObservationIgnored
  nonisolated(unsafe) private var itemFailureObserver: (any NSObjectProtocol)?

  init() {
    player.actionAtItemEnd = .none
    player.isMuted = isMuted
    #if targetEnvironment(simulator)
      simulatorPreviewRenderer.onRenderingFailure = { [weak self] error in
        self?.failRender(message: error.localizedDescription)
      }
    #endif
    observePlaybackStatus()
    observePlaybackTime()
  }

  deinit {
    if let endObserver {
      NotificationCenter.default.removeObserver(endObserver)
    }
    if let timeObserver {
      player.removeTimeObserver(timeObserver)
    }
    playbackStatusObserver?.invalidate()
    itemStatusObserver?.invalidate()
    if let itemFailureObserver {
      NotificationCenter.default.removeObserver(itemFailureObserver)
    }
  }

  /// Selects a source while withholding raw frames until its recipe is ready.
  func load(_ source: VideoSource) {
    guard loadedSource?.id != source.id else { return }
    sourcePreparationTask?.cancel()
    sourcePreparationTask = nil
    sourceGeneration &+= 1
    itemGeneration &+= 1
    loadedSource = source
    desiredRenderRequest = nil
    temporalPreviewState = nil
    preparingTemporalSourceID = nil
    renderState = .preparing
    lutPreviewSource = nil
    lastScheduledFrameTime = nil
    isPlaybackRequested = true
    player.pause()
    isPlaying = false
    playbackTime = 0
    playbackDuration = 0
    presentationAspectRatio = 16 / 9
    preservedPlaybackPosition = nil
    replacementSeekGeneration = nil
    pendingCompositionAfterReplacementSeek = nil
    #if targetEnvironment(simulator)
      simulatorPreviewSource = nil
      simulatorPreviewSourceID = nil
      preparingSimulatorSourceID = nil
      simulatorPreviewRenderer.reset()
    #endif
    player.currentItem?.cancelPendingSeeks()
    player.replaceCurrentItem(with: nil)
    stopObservingCurrentItem()
    scheduleFrameCapture(at: .zero, debounce: false)
  }

  /// Releases the current preview when the last video leaves the collection.
  func clear() {
    sourcePreparationTask?.cancel()
    sourcePreparationTask = nil
    sourceGeneration &+= 1
    itemGeneration &+= 1
    frameCaptureTask?.cancel()
    frameCaptureTask = nil
    loadedSource = nil
    desiredRenderRequest = nil
    temporalPreviewState = nil
    preparingTemporalSourceID = nil
    renderState = .empty
    lutPreviewSource = nil
    lastScheduledFrameTime = nil
    isPlaybackRequested = false
    isPlaying = false
    playbackTime = 0
    playbackDuration = 0
    presentationAspectRatio = 16 / 9
    isSeeking = false
    shouldResumePlaybackAfterSeeking = false
    preservedPlaybackPosition = nil
    isRenderingSuspended = false
    replacementSeekGeneration = nil
    pendingCompositionAfterReplacementSeek = nil
    #if targetEnvironment(simulator)
      simulatorPreviewSource = nil
      simulatorPreviewSourceID = nil
      preparingSimulatorSourceID = nil
      simulatorPreviewRenderer.reset()
    #endif
    player.currentItem?.cancelPendingSeeks()
    player.replaceCurrentItem(with: nil)
    stopObservingCurrentItem()
  }

  /// Applies one immutable recipe to the source's reusable temporal topology.
  ///
  /// Only a source change creates another topology and player item. Enablement
  /// and LUT changes replace the item's video composition in place.
  /// Strength and film-grain edits update values consumed by subsequent frames.
  func apply(
    recipe: FargVideoRenderRecipe,
    for source: VideoSource,
    colorInfo: VideoColorInfo?,
    change: VideoPreviewRecipeChange = .complete
  ) {
    let previousRequest = desiredRenderRequest
    let request = DesiredRenderRequest(
      recipe: recipe,
      source: source,
      colorInfo: colorInfo ?? .sdrRec709
    )
    desiredRenderRequest = request
    guard isRenderingSuspended == false else { return }

    #if targetEnvironment(simulator)
      prepareSimulatorPreviewIfNeeded(for: request)
      return
    #endif

    guard
      let temporalPreviewState,
      temporalPreviewState.sourceID == source.id
    else {
      renderState = .preparing
      prepareTemporalSourceIfNeeded(for: source)
      return
    }

    temporalPreviewState.strength.update(
      strength: recipe.motionBlur.strength
    )

    if change == .motionBlur,
      previousRequest?.source.id == source.id,
      previousRequest?.recipe.motionBlur.isEnabled
        == recipe.motionBlur.isEnabled,
      player.currentItem?.asset === temporalPreviewState.source.asset
    {
      // Strength is sampled once at the start of each compositor request, so
      // this edit neither invalidates queued playback nor resets the playhead.
      return
    }

    if change == .parametricDocument {
      temporalPreviewState.document.update(document: recipe.document)
      if previousRequest?.source.id == source.id,
        player.currentItem?.asset === temporalPreviewState.source.asset
      {
        // The complete document is sampled once per compositor request, so
        // color and grain edits update without replacing the composition or
        // resetting the playhead.
        return
      }
    }

    installLatestComposition()
  }

  #if targetEnvironment(simulator)

    /// Prepares a raw decoder item without installing `videoComposition`.
    ///
    /// Optical Flow is unavailable in Simulator independently of the iOS 27
    /// playback regression. All supported current-frame features continue to
    /// run in `SimulatorVideoPreviewRenderer` rather than being bypassed.
    private func prepareSimulatorPreviewIfNeeded(
      for request: DesiredRenderRequest
    ) {
      guard request.recipe.motionBlur.isEnabled == false else {
        // A current-frame source preparation may still be in flight when the
        // user enables the Simulator-unsupported temporal path. Invalidate it
        // before surfacing the error so it cannot later reinstall a bypass
        // Preview that silently ignores Motion Blur.
        sourcePreparationTask?.cancel()
        sourcePreparationTask = nil
        preparingSimulatorSourceID = nil
        sourceGeneration &+= 1
        failRender(message: MotionBlurError.unavailable.localizedDescription)
        return
      }

      if simulatorPreviewSourceID == request.source.id,
        let simulatorPreviewSource
      {
        // Export suspension detaches the raw item but intentionally retains
        // source geometry. Re-enter the installer so resume can create a new
        // decoder/output pair instead of updating a detached renderer.
        installSimulatorPreview(
          request: request,
          source: simulatorPreviewSource
        )
        return
      }
      guard preparingSimulatorSourceID != request.source.id else { return }

      sourcePreparationTask?.cancel()
      preparingSimulatorSourceID = request.source.id
      renderState = .preparing
      let generation = sourceGeneration
      let source = request.source
      sourcePreparationTask = Task { [weak self] in
        do {
          let preparedSource = try await SimulatorVideoPreviewSource.prepare(
            asset: source.asset
          )
          try Task.checkCancellation()
          guard
            let self,
            self.sourceGeneration == generation,
            self.loadedSource?.id == source.id,
            let latestRequest = self.desiredRenderRequest,
            latestRequest.source.id == source.id,
            latestRequest.recipe.motionBlur.isEnabled == false
          else {
            return
          }

          self.sourcePreparationTask = nil
          self.preparingSimulatorSourceID = nil
          self.simulatorPreviewSource = preparedSource
          self.simulatorPreviewSourceID = source.id
          self.updatePresentationAspectRatio(
            from: preparedSource.displaySize
          )
          self.installSimulatorPreview(
            request: latestRequest,
            source: preparedSource
          )
        } catch is CancellationError {
          guard
            let self,
            self.sourceGeneration == generation,
            self.preparingSimulatorSourceID == source.id
          else {
            return
          }
          self.sourcePreparationTask = nil
          self.preparingSimulatorSourceID = nil
          return
        } catch {
          guard
            let self,
            self.sourceGeneration == generation,
            self.loadedSource?.id == source.id
          else {
            return
          }
          self.sourcePreparationTask = nil
          self.preparingSimulatorSourceID = nil
          self.failRender(message: error.localizedDescription)
        }
      }
    }

    /// Installs one raw item and preserves the transport state across sources.
    private func installSimulatorPreview(
      request: DesiredRenderRequest,
      source: SimulatorVideoPreviewSource
    ) {
      if let item = player.currentItem,
        item.asset === request.source.asset
      {
        simulatorPreviewRenderer.update(
          source: source,
          recipe: request.recipe,
          sourceColorInfo: request.colorInfo
        )
        if item.status == .readyToPlay {
          renderState = .ready
        }
        return
      }

      let currentTime = player.currentTime()
      let playbackPosition =
        preservedPlaybackPosition
        ?? (currentTime.seconds.isFinite && currentTime.seconds >= 0
          ? currentTime
          : .zero)
      renderState = .preparing
      player.pause()
      isPlaying = false
      itemGeneration &+= 1
      let generation = itemGeneration
      replacementSeekGeneration = generation
      pendingCompositionAfterReplacementSeek = nil

      let item = AVPlayerItem(asset: request.source.asset)
      simulatorPreviewRenderer.install(
        item: item,
        source: source,
        recipe: request.recipe,
        sourceColorInfo: request.colorInfo
      )
      player.replaceCurrentItem(with: item)
      observe(item: item, itemGeneration: generation)
      player.seek(
        to: playbackPosition,
        toleranceBefore: .zero,
        toleranceAfter: .zero
      ) { [weak self] finished in
        Task { @MainActor [weak self] in
          guard
            let self,
            self.itemGeneration == generation,
            self.replacementSeekGeneration == generation
          else {
            return
          }
          self.replacementSeekGeneration = nil
          if finished {
            self.preservedPlaybackPosition = nil
            if let latestRequest = self.desiredRenderRequest,
              latestRequest.source.id == request.source.id
            {
              self.simulatorPreviewRenderer.update(
                source: source,
                recipe: latestRequest.recipe,
                sourceColorInfo: latestRequest.colorInfo
              )
            }
            self.handleCurrentItemStatus(itemGeneration: generation)
          } else {
            self.failRender(
              message: "Färg couldn't position the prepared preview."
            )
          }
        }
      }
    }

  #endif

  /// Builds the source-owned three-track asset exactly once per selected clip.
  private func prepareTemporalSourceIfNeeded(for source: VideoSource) {
    guard temporalPreviewState?.sourceID != source.id else { return }
    guard preparingTemporalSourceID != source.id else { return }

    sourcePreparationTask?.cancel()
    preparingTemporalSourceID = source.id
    let generation = sourceGeneration
    sourcePreparationTask = Task { [weak self] in
      do {
        let preparedSource =
          try await FargVideoRenderPipeline()
          .prepareTemporalPreviewSource(asset: source.asset)
        try Task.checkCancellation()
        guard
          let self,
          self.sourceGeneration == generation,
          self.loadedSource?.id == source.id
        else {
          return
        }
        let strength = MotionBlurStrengthSource(
          strength:
            self.desiredRenderRequest?.recipe.motionBlur.strength
            ?? MotionBlurSettings.disabled.strength
        )
        let document = ParametricDocumentSource(
          document:
            self.desiredRenderRequest?.recipe.document
            ?? EditingDocument()
        )
        self.updatePresentationAspectRatio(
          from: preparedSource.sourceDisplaySize
        )
        self.temporalPreviewState = TemporalPreviewState(
          sourceID: source.id,
          source: preparedSource,
          strength: strength,
          document: document
        )
        self.preparingTemporalSourceID = nil
        self.sourcePreparationTask = nil

        guard
          self.isRenderingSuspended == false,
          self.desiredRenderRequest?.source.id == source.id
        else {
          return
        }
        self.installLatestComposition()
      } catch is CancellationError {
        return
      } catch {
        guard
          let self,
          self.sourceGeneration == generation,
          self.loadedSource?.id == source.id
        else {
          return
        }
        self.preparingTemporalSourceID = nil
        self.sourcePreparationTask = nil
        self.failRender(
          message: error.localizedDescription
        )
      }
    }
  }

  /// Installs the latest composition while preserving the current player item.
  private func installLatestComposition() {
    guard
      isRenderingSuspended == false,
      let request = desiredRenderRequest,
      let temporalPreviewState,
      temporalPreviewState.sourceID == request.source.id
    else {
      return
    }

    temporalPreviewState.strength.update(
      strength: request.recipe.motionBlur.strength
    )

    do {
      let documentSource = ParametricDocumentSource(
        document: request.recipe.document
      )
      let prepared = try FargVideoRenderPipeline().makeTemporalPreview(
        source: temporalPreviewState.source,
        recipe: request.recipe,
        colorInfo: request.colorInfo,
        strengthSource: temporalPreviewState.strength,
        documentSource: documentSource
      )
      var updatedTemporalPreviewState = temporalPreviewState
      updatedTemporalPreviewState.document = documentSource
      self.temporalPreviewState = updatedTemporalPreviewState
      install(prepared: prepared)
    } catch {
      failRender(message: error.localizedDescription)
    }
  }

  /// Invalidates a preview when recipe creation fails before preparation starts.
  func failCurrentRender(_ error: any Error) {
    sourcePreparationTask?.cancel()
    sourcePreparationTask = nil
    preparingTemporalSourceID = nil
    #if targetEnvironment(simulator)
      preparingSimulatorSourceID = nil
    #endif
    sourceGeneration &+= 1
    desiredRenderRequest = nil
    replacementSeekGeneration = nil
    pendingCompositionAfterReplacementSeek = nil
    failRender(message: error.localizedDescription)
  }

  /// Starts or resumes playback.
  func play() {
    isPlaybackRequested = true
    guard renderState == .ready else { return }
    player.play()
  }

  /// Pauses playback at its current position.
  func pause() {
    isPlaybackRequested = false
    isPlaying = false
    player.pause()
  }

  /// Detaches the expensive temporal pipeline while another renderer owns it.
  ///
  /// Pausing alone keeps the player item, custom compositor, VideoToolbox
  /// session, and IOSurface pool alive. Export uses a separate compositor, so
  /// releasing the preview item prevents both pipelines from overlapping.
  func suspendRendering() {
    isRenderingSuspended = true
    sourcePreparationTask?.cancel()
    sourcePreparationTask = nil
    preparingTemporalSourceID = nil
    #if targetEnvironment(simulator)
      preparingSimulatorSourceID = nil
    #endif
    sourceGeneration &+= 1

    isPlaybackRequested = false
    isPlaying = false
    detachCurrentItem(preservingPlaybackPosition: true)
    renderState = loadedSource == nil ? .empty : .preparing
  }

  /// Allows the editor to install its latest recipe after exclusive work ends.
  func resumeRendering() {
    isRenderingSuspended = false
  }

  /// Switches between playing and paused states.
  func togglePlayback() {
    if isPlaying {
      pause()
    } else {
      play()
    }
  }

  /// Switches preview audio between its audible and muted states.
  func toggleMute() {
    isMuted.toggle()
    player.isMuted = isMuted
  }

  /// Pauses playback and remembers whether it should resume after scrubbing.
  func beginSeeking() {
    guard isSeeking == false else { return }
    isSeeking = true
    shouldResumePlaybackAfterSeeking = isPlaying
    pause()
  }

  /// Seeks to a normalized position within the current video.
  func seek(toProgress progress: Double) {
    guard playbackDuration > 0 else { return }
    let boundedProgress = min(max(progress, 0), 1)
    let seconds = playbackDuration * boundedProgress
    playbackTime = seconds
    player.seek(
      to: CMTime(seconds: seconds, preferredTimescale: 600),
      toleranceBefore: .zero,
      toleranceAfter: .zero
    )
  }

  /// Completes a scrub and restores playback only if it was active beforehand.
  func endSeeking() {
    guard isSeeking else { return }
    isSeeking = false
    let shouldResume = shouldResumePlaybackAfterSeeking
    shouldResumePlaybackAfterSeeking = false
    if shouldResume {
      play()
    }
  }

  /// Captures only stopped source frames; live LUT cards never follow playback.
  private func observePlaybackStatus() {
    playbackStatusObserver = player.observe(
      \.timeControlStatus,
      options: [.new]
    ) { [weak self] player, _ in
      Task { @MainActor [weak self] in
        self?.isPlaying = player.timeControlStatus != .paused
        guard player.timeControlStatus == .paused else { return }
        self?.scheduleFrameCapture(
          at: player.currentTime(),
          debounce: true
        )
      }
    }
  }

  /// A seek while already paused does not change `timeControlStatus`.
  ///
  /// The periodic callback observes those timeline changes and debounces image
  /// generation until the scrubber settles.
  private func observePlaybackTime() {
    let interval = CMTime(seconds: 0.2, preferredTimescale: 600)
    timeObserver = player.addPeriodicTimeObserver(
      forInterval: interval,
      queue: .main
    ) { [weak self] time in
      Task { @MainActor [weak self] in
        guard let self else { return }
        self.updatePlaybackClock(at: time)
        guard self.player.timeControlStatus == .paused else { return }
        self.scheduleFrameCapture(at: time, debounce: true)
      }
    }
  }

  private func updatePlaybackClock(at time: CMTime) {
    if isSeeking == false, time.seconds.isFinite {
      playbackTime = max(time.seconds, 0)
    }

    guard
      let duration = player.currentItem?.duration.seconds,
      duration.isFinite,
      duration > 0
    else {
      return
    }
    playbackDuration = duration
  }

  private func scheduleFrameCapture(
    at time: CMTime,
    debounce: Bool
  ) {
    guard Self.canCaptureFrame(at: time) else { return }
    guard let source = loadedSource else { return }
    guard lastScheduledFrameTime != time else { return }
    lastScheduledFrameTime = time
    frameCaptureTask?.cancel()
    frameCaptureTask = Task { [weak self] in
      if debounce {
        try? await Task.sleep(for: .milliseconds(180))
      }
      guard Task.isCancelled == false else { return }

      let generator = AVAssetImageGenerator(asset: source.asset)
      generator.appliesPreferredTrackTransform = true
      generator.dynamicRangePolicy = .matchSource
      let maximumPixelSize = CGFloat(
        LUTPreviewSourceImage.maximumPixelSize
      )
      generator.maximumSize = CGSize(
        width: maximumPixelSize,
        height: maximumPixelSize
      )
      // A stopped preview must represent the playhead, not a nearby keyframe.
      generator.requestedTimeToleranceBefore = .zero
      generator.requestedTimeToleranceAfter = .zero
      do {
        let result = try await generator.image(at: time)
        guard
          Task.isCancelled == false,
          self?.loadedSource?.id == source.id
        else {
          return
        }
        self?.lutPreviewSource = LUTPreviewSourceImage(
          id: UUID().uuidString,
          image: result.image
        )
      } catch is CancellationError {
        return
      } catch {
        // The video player remains usable even if this optional still fails.
        if self?.lastScheduledFrameTime == time {
          self?.lastScheduledFrameTime = nil
        }
      }
    }
  }

  /// Rejects player clock placeholders before they can replace a valid still
  /// request with an `AVAssetImageGenerator` request at an invalid time.
  static func canCaptureFrame(at time: CMTime) -> Bool {
    time.isNumeric
      && time.seconds.isFinite
      && CMTimeCompare(time, .zero) >= 0
  }

  private func observe(
    item: AVPlayerItem,
    itemGeneration: UInt
  ) {
    stopObservingCurrentItem()

    endObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime,
      object: item,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor [weak self] in
        guard
          let self,
          self.itemGeneration == itemGeneration,
          self.player.currentItem === item
        else {
          return
        }
        self.playbackTime = 0
        self.player.seek(to: .zero)
        self.play()
      }
    }

    itemStatusObserver = item.observe(
      \.status,
      options: [.initial, .new]
    ) { [weak self] item, _ in
      Task { @MainActor [weak self] in
        self?.handleCurrentItemStatus(itemGeneration: itemGeneration)
      }
    }

    itemFailureObserver = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemFailedToPlayToEndTime,
      object: item,
      queue: .main
    ) { [weak self] notification in
      let message =
        (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? any Error)?
        .localizedDescription
      Task { @MainActor [weak self] in
        guard
          let self,
          self.itemGeneration == itemGeneration,
          self.player.currentItem === item
        else {
          return
        }
        self.failRender(
          message: message ?? "The preview renderer failed."
        )
      }
    }
  }

  private func stopObservingCurrentItem() {
    if let endObserver {
      NotificationCenter.default.removeObserver(endObserver)
      self.endObserver = nil
    }
    itemStatusObserver?.invalidate()
    itemStatusObserver = nil
    if let itemFailureObserver {
      NotificationCenter.default.removeObserver(itemFailureObserver)
      self.itemFailureObserver = nil
    }
  }

  private func handleCurrentItemStatus(itemGeneration: UInt) {
    guard
      self.itemGeneration == itemGeneration,
      let item = player.currentItem
    else {
      return
    }

    switch item.status {
    case .unknown:
      break
    case .readyToPlay:
      guard replacementSeekGeneration != itemGeneration else {
        return
      }
      renderState = .ready
      if isPlaybackRequested {
        player.play()
      }
    case .failed:
      failRender(
        message: item.error?.localizedDescription ?? "The preview renderer failed."
      )
    @unknown default:
      failRender(
        message: "The preview renderer entered an unknown state."
      )
    }
  }

  private func failRender(message: String) {
    player.pause()
    isPlaying = false
    replacementSeekGeneration = nil
    detachCurrentItem(preservingPlaybackPosition: true)
    renderState = .failed(message)
  }

  private func detachCurrentItem(
    preservingPlaybackPosition: Bool
  ) {
    itemGeneration &+= 1
    player.currentItem?.cancelPendingSeeks()
    if preservingPlaybackPosition {
      let currentTime = player.currentTime()
      if currentTime.seconds.isFinite, currentTime.seconds >= 0 {
        preservedPlaybackPosition = currentTime
      }
    }
    replacementSeekGeneration = nil
    pendingCompositionAfterReplacementSeek = nil
    player.pause()
    #if targetEnvironment(simulator)
      simulatorPreviewRenderer.reset()
    #endif
    player.replaceCurrentItem(with: nil)
    stopObservingCurrentItem()
  }

  private func install(prepared: PreparedFargVideoRender) {
    if let item = player.currentItem,
      item.asset === prepared.asset
    {
      if replacementSeekGeneration == itemGeneration {
        // A recipe change can arrive while the initial replacement seek is
        // still positioning this item. Keep only the latest composition and
        // install it after that seek completes.
        pendingCompositionAfterReplacementSeek = prepared
        return
      }
      // Mode, LUT, and color changes remain on the same decoder, playhead, and
      // audio clock.
      item.videoComposition = prepared.videoComposition
      if item.status == .readyToPlay {
        renderState = .ready
      }
      return
    }

    let currentTime = player.currentTime()
    // The initial editor load has no installed item, so AVPlayer reports an
    // invalid time that AVPlayerItem cannot seek to after replacement.
    let playbackPosition =
      preservedPlaybackPosition
      ?? (currentTime.seconds.isFinite && currentTime.seconds >= 0
        ? currentTime
        : .zero)
    renderState = .preparing
    player.pause()
    isPlaying = false
    itemGeneration &+= 1
    let generation = itemGeneration
    replacementSeekGeneration = generation
    pendingCompositionAfterReplacementSeek = nil
    let item = AVPlayerItem(asset: prepared.asset)
    item.videoComposition = prepared.videoComposition
    player.replaceCurrentItem(with: item)
    observe(item: item, itemGeneration: generation)
    player.seek(
      to: playbackPosition,
      toleranceBefore: .zero,
      toleranceAfter: .zero
    ) { [weak self] finished in
      Task { @MainActor [weak self] in
        guard
          let self,
          self.itemGeneration == generation,
          self.replacementSeekGeneration == generation
        else {
          return
        }
        self.replacementSeekGeneration = nil
        if finished {
          self.preservedPlaybackPosition = nil
          if let pendingComposition =
            self.pendingCompositionAfterReplacementSeek,
            pendingComposition.asset === item.asset
          {
            item.videoComposition =
              pendingComposition.videoComposition
          }
          self.pendingCompositionAfterReplacementSeek = nil
          self.handleCurrentItemStatus(itemGeneration: generation)
        } else {
          self.failRender(
            message: "Färg couldn't position the prepared preview."
          )
        }
      }
    }
  }

  private func updatePresentationAspectRatio(from renderSize: CGSize) {
    guard
      renderSize.width.isFinite,
      renderSize.height.isFinite,
      renderSize.width > 0,
      renderSize.height > 0
    else {
      return
    }
    presentationAspectRatio = renderSize.width / renderSize.height
  }
}
