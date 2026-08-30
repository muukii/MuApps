//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AVFoundation
import FargMotionBlur
import FargStabilization
import Foundation

/// Whether Farg currently has a visible Preview surface.
///
/// `ready` means a last-good player item is available. It does not by itself
/// prove that the item contains the editor's latest recipe; callers that start
/// work from authored state must also check `isLatestRecipeReady`.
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

/// Tracks whether the latest authored recipe has reached the Preview item.
///
/// Keeping this separate from `VideoPreviewRenderState` lets Farg continue
/// displaying a last-good item during an expensive stabilization replan while
/// preventing Export from claiming parity with that older visible result.
nonisolated enum VideoPreviewRecipeState: Equatable, Sendable {
  /// No authored recipe can currently be installed.
  case unavailable

  /// An authored recipe exists but has not reached the Preview item.
  ///
  /// Work may be actively preparing or intentionally suspended for Export.
  case pending(generation: UInt)

  /// The authored generation has reached the Preview item or its live sources.
  case ready(generation: UInt)

  var isReady: Bool {
    guard case .ready = self else { return false }
    return true
  }

  var pendingGeneration: UInt? {
    guard case .pending(let generation) = self else { return nil }
    return generation
  }

  /// Completes only the generation that is still pending.
  ///
  /// A cancelled worker can finish after a newer edit. Returning the unchanged
  /// state for that stale result prevents it from re-enabling Export.
  func completing(generation: UInt) -> Self {
    guard case .pending(let pendingGeneration) = self,
      pendingGeneration == generation
    else {
      return self
    }
    return .ready(generation: generation)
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

/// Crop-policy summary installed for one concrete Preview source.
struct VideoPreviewStabilizationSummary: Equatable, Sendable {
  let sourceID: VideoSource.ID
  let value: FargStabilizationPlanSummary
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
  private struct DesiredRenderRequest: Sendable {
    let recipe: FargVideoRenderRecipe
    let source: VideoSource
    let colorInfo: VideoColorInfo
    let recipeGeneration: UInt
  }

  /// Source-owned runtime state reused by every Preview presentation mode.
  ///
  /// The three-track asset is independent of editor layout, LUT, enablement,
  /// Strength, and parametric features. The strength source and installed
  /// strength source exposes only changes that are safe for the temporal
  /// composition to consume live. Current-frame documents live in the final
  /// Metal renderer instead.
  private struct TemporalPreviewState: Sendable {
    let sourceID: VideoSource.ID
    let source: PreparedMotionBlurSource
    let strength: MotionBlurStrengthSource
  }

  /// Defers a newer composition while an initial replacement seek completes.
  ///
  /// The generation travels with the composition so installing an older
  /// deferred result cannot mark a newer authored recipe ready.
  private struct PendingCompositionAfterReplacementSeek {
    let prepared: PreparedFargVideoPreviewStage
    var request: DesiredRenderRequest
  }

  let player = AVPlayer()

  /// Final presentation renderer shared by Simulator and physical devices.
  ///
  /// It caches the current player frame so parametric edits remain visible
  /// while `AVPlayer` is paused and issues no new composition requests.
  let previewRenderer = VideoPreviewRenderer()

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

  /// Installation state for the editor's latest authored render recipe.
  private(set) var latestRecipeState: VideoPreviewRecipeState = .unavailable

  /// Whether the latest authored recipe reached Preview's rendering graph.
  ///
  /// Export must also require `renderState == .ready`; this property describes
  /// content freshness, not AVPlayer surface availability.
  var isLatestRecipeReady: Bool {
    latestRecipeState.isReady
  }

  /// Crop-policy result installed for the selected video's current Preview.
  ///
  /// The value remains separate from authored clip settings so the UI can
  /// distinguish requested Strength from a segment that was attenuated to keep
  /// automatic crop inside its limit.
  private(set) var stabilizationSummary: VideoPreviewStabilizationSummary?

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
  // Mutated only on the main actor; read in the nonisolated deinit after the
  // last reference is gone, so cancellation cannot race another mutation.
  @ObservationIgnored
  nonisolated(unsafe) private var compositionPreparationTask: Task<Void, Never>?
  private var compositionGeneration: UInt = 0
  private var recipeGeneration: UInt = 0
  private var itemGeneration: UInt = 0
  private var frameCaptureTask: Task<Void, Never>?
  private var lastScheduledFrameTime: CMTime?
  private var isPlaybackRequested = false
  private var replacementSeekGeneration: UInt?
  private var pendingCompositionAfterReplacementSeek: PendingCompositionAfterReplacementSeek?
  private var isSeeking = false
  private var shouldResumePlaybackAfterSeeking = false
  private var preservedPlaybackPosition: CMTime?
  private var isRenderingSuspended = false
  #if targetEnvironment(simulator)
    private var simulatorPreviewSource: VideoPreviewRenderSource?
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
    previewRenderer.onRenderingFailure = { [weak self] error in
      self?.failRender(message: error.localizedDescription)
    }
    observePlaybackStatus()
    observePlaybackTime()
  }

  deinit {
    compositionPreparationTask?.cancel()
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
    // The first selected clip keeps the editor's existing autoplay behavior.
    // Subsequent VideoStrip selections preserve the user's transport intent so
    // replacing the player item does not turn an explicit Pause into Play.
    let shouldRequestPlayback = Self.shouldRequestPlaybackAfterLoadingSource(
      hasLoadedSource: loadedSource != nil,
      isPlaybackRequested: isPlaybackRequested
    )
    invalidateCompositionPreparation()
    sourcePreparationTask?.cancel()
    sourcePreparationTask = nil
    sourceGeneration &+= 1
    itemGeneration &+= 1
    loadedSource = source
    desiredRenderRequest = nil
    temporalPreviewState = nil
    preparingTemporalSourceID = nil
    renderState = .preparing
    stabilizationSummary = nil
    lutPreviewSource = nil
    lastScheduledFrameTime = nil
    isPlaybackRequested = shouldRequestPlayback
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
    #endif
    previewRenderer.reset()
    player.currentItem?.cancelPendingSeeks()
    player.replaceCurrentItem(with: nil)
    stopObservingCurrentItem()
    scheduleFrameCapture(at: .zero, debounce: false)
  }

  /// Keeps initial Preview autoplay while preserving explicit Pause across
  /// subsequent source replacements.
  nonisolated static func shouldRequestPlaybackAfterLoadingSource(
    hasLoadedSource: Bool,
    isPlaybackRequested: Bool
  ) -> Bool {
    hasLoadedSource == false || isPlaybackRequested
  }

  /// Releases the current preview when the last video leaves the collection.
  func clear() {
    invalidateCompositionPreparation()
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
    stabilizationSummary = nil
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
    #endif
    previewRenderer.reset()
    player.currentItem?.cancelPendingSeeks()
    player.replaceCurrentItem(with: nil)
    stopObservingCurrentItem()
  }

  /// Applies one immutable recipe to the source's reusable temporal topology.
  ///
  /// Only a source change creates another topology and player item. Temporal
  /// enablement changes replace the item's video composition in place. Strength
  /// remains live upstream; color and grain invalidate the final cached frame.
  func apply(
    recipe: FargVideoRenderRecipe,
    for source: VideoSource,
    colorInfo: VideoColorInfo?,
    change: VideoPreviewRecipeChange = .complete
  ) {
    #if !targetEnvironment(simulator)
      let previousRequest = desiredRenderRequest
    #endif
    recipeGeneration &+= 1
    let request = DesiredRenderRequest(
      recipe: recipe,
      source: source,
      colorInfo: colorInfo ?? .sdrRec709,
      recipeGeneration: recipeGeneration
    )
    desiredRenderRequest = request
    latestRecipeState = .pending(generation: request.recipeGeneration)
    guard isRenderingSuspended == false else { return }

    #if targetEnvironment(simulator)
      prepareSimulatorPreviewIfNeeded(for: request)
    #else
      guard
        let temporalPreviewState,
        temporalPreviewState.sourceID == source.id
      else {
        _ = beginCompositionPreparation()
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
        // A pending Stabilization plan still owns an older complete recipe;
        // restart it so its eventual composition cannot lose this live edit.
        finishLiveRecipeUpdate(generation: request.recipeGeneration)
        return
      }

      if change == .parametricDocument {
        if previousRequest?.source.id == source.id,
          player.currentItem?.asset === temporalPreviewState.source.asset
        {
          // Recipe invalidation redraws the renderer's cached temporal frame, so
          // color and grain edits do not require playback, a seek, or composition
          // replacement.
          // If Stabilization is still resolving, restart from the latest recipe
          // so its eventual composition cannot commit an older complete recipe.
          previewRenderer.update(
            recipe: recipe,
            sourceColorInfo: request.colorInfo
          )
          finishLiveRecipeUpdate(generation: request.recipeGeneration)
          return
        }
      }

      installLatestComposition()
    #endif
  }

  /// Commits a live edit or carries it into the composition still in flight.
  private func finishLiveRecipeUpdate(generation: UInt) {
    if compositionPreparationTask != nil {
      installLatestComposition()
      return
    }
    if var pendingCompositionAfterReplacementSeek {
      guard
        let request = desiredRenderRequest,
        request.recipeGeneration == generation
      else {
        return
      }
      // Strength remains live in the deferred composition, while the final
      // renderer already owns the latest current-frame recipe.
      pendingCompositionAfterReplacementSeek.request = request
      self.pendingCompositionAfterReplacementSeek =
        pendingCompositionAfterReplacementSeek
      return
    }
    completeRecipeInstallation(generation: generation)
  }

  #if targetEnvironment(simulator)

    /// Prepares a raw decoder item without installing `videoComposition`.
    ///
    /// Optical Flow is unavailable in Simulator independently of the iOS 27
    /// playback regression. All supported current-frame features continue to
    /// run in `VideoPreviewRenderer` rather than being bypassed.
    private func prepareSimulatorPreviewIfNeeded(
      for request: DesiredRenderRequest
    ) {
      guard request.recipe.stabilization == nil else {
        sourcePreparationTask?.cancel()
        sourcePreparationTask = nil
        preparingSimulatorSourceID = nil
        sourceGeneration &+= 1
        failRender(
          message: StabilizationError.unsupportedMotionEstimationEnvironment
            .localizedDescription
        )
        return
      }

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

      _ = beginCompositionPreparation()
      let recipeGeneration = request.recipeGeneration

      if simulatorPreviewSourceID == request.source.id,
        let simulatorPreviewSource
      {
        // Export suspension detaches the raw item but intentionally retains
        // source geometry. Re-enter the installer so resume can create a new
        // decoder/output pair instead of updating a detached renderer.
        installSimulatorPreview(
          request: request,
          source: simulatorPreviewSource,
          recipeGeneration: recipeGeneration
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
          let preparedSource = try await VideoPreviewRenderSource.prepareRaw(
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
            source: preparedSource,
            recipeGeneration: latestRequest.recipeGeneration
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
      source: VideoPreviewRenderSource,
      recipeGeneration: UInt
    ) {
      if let item = player.currentItem,
        item.asset === request.source.asset
      {
        previewRenderer.update(
          source: source,
          recipe: request.recipe,
          sourceColorInfo: request.colorInfo
        )
        completeRecipeInstallation(generation: recipeGeneration)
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
      previewRenderer.install(
        item: item,
        source: source,
        recipe: request.recipe,
        sourceColorInfo: request.colorInfo
      )
      completeRecipeInstallation(generation: recipeGeneration)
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
              self.previewRenderer.update(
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
        self.updatePresentationAspectRatio(
          from: preparedSource.sourceDisplaySize
        )
        self.temporalPreviewState = TemporalPreviewState(
          sourceID: source.id,
          source: preparedSource,
          strength: strength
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

    let generation = beginCompositionPreparation()
    guard let stabilizationRecipe = request.recipe.stabilization else {
      installLatestCompositionSynchronously(
        request: request,
        temporalPreviewState: temporalPreviewState
      )
      return
    }

    // Keep the last-good composition visible while a Strength edit resolves.
    // Initial source installation is already preparing because no item exists.
    if player.currentItem == nil {
      renderState = .preparing
    }
    let sourceID = request.source.id
    let mode: MotionBlurRenderingMode =
      request.recipe.motionBlur.isEnabled
      ? .opticalFlow(strength: temporalPreviewState.strength)
      : .currentFrame
    let source = temporalPreviewState.source
    compositionPreparationTask = Task.detached(priority: .userInitiated) {
      [weak self] in
      do {
        // Plan resolution can evaluate every source PTS across many Strength
        // candidates. Keep only this CPU work off the main actor; AVFoundation
        // composition construction and player installation remain serialized
        // by `finishCompositionPreparation` below.
        let resolution = try FargVideoRenderPipeline.makeStabilizationResolution(
          recipe: stabilizationRecipe,
          source: source,
          mode: mode
        )
        try Task.checkCancellation()
        await self?.finishCompositionPreparation(
          resolution: resolution,
          request: request,
          sourceID: sourceID,
          generation: generation
        )
      } catch is CancellationError {
        return
      } catch {
        await self?.finishCompositionPreparation(
          errorMessage: error.localizedDescription,
          sourceID: sourceID,
          generation: generation
        )
      }
    }
  }

  /// Builds an inexpensive or already-resolved composition on the main actor.
  private func installLatestCompositionSynchronously(
    request: DesiredRenderRequest,
    temporalPreviewState: TemporalPreviewState,
    stabilizationResolution: StabilizationPlanResolution? = nil
  ) {
    do {
      let prepared = try FargVideoRenderPipeline().makeTemporalPreviewStage(
        source: temporalPreviewState.source,
        recipe: request.recipe,
        colorInfo: request.colorInfo,
        strengthSource: temporalPreviewState.strength,
        stabilizationResolution: stabilizationResolution
      )
      install(
        prepared: prepared,
        request: request
      )
    } catch {
      failRender(message: error.localizedDescription)
    }
  }

  /// Accepts only the newest plan, then constructs and installs AVFoundation state.
  private func finishCompositionPreparation(
    resolution: StabilizationPlanResolution,
    request: DesiredRenderRequest,
    sourceID: VideoSource.ID,
    generation: UInt
  ) {
    guard
      Self.acceptsCompositionPreparation(
        completedGeneration: generation,
        currentGeneration: compositionGeneration,
        completedSourceID: sourceID,
        loadedSourceID: loadedSource?.id,
        desiredSourceID: desiredRenderRequest?.source.id,
        isRenderingSuspended: isRenderingSuspended
      ),
      let temporalPreviewState,
      temporalPreviewState.sourceID == sourceID
    else {
      return
    }
    compositionPreparationTask = nil
    installLatestCompositionSynchronously(
      request: request,
      temporalPreviewState: temporalPreviewState,
      stabilizationResolution: resolution
    )
  }

  /// Surfaces a failure only while it still belongs to the latest request.
  private func finishCompositionPreparation(
    errorMessage: String,
    sourceID: VideoSource.ID,
    generation: UInt
  ) {
    guard
      Self.acceptsCompositionPreparation(
        completedGeneration: generation,
        currentGeneration: compositionGeneration,
        completedSourceID: sourceID,
        loadedSourceID: loadedSource?.id,
        desiredSourceID: desiredRenderRequest?.source.id,
        isRenderingSuspended: isRenderingSuspended
      )
    else {
      return
    }
    compositionPreparationTask = nil
    failRender(message: errorMessage)
  }

  /// Invalidates the previous worker before issuing another install generation.
  @discardableResult
  private func beginCompositionPreparation() -> UInt {
    compositionPreparationTask?.cancel()
    compositionPreparationTask = nil
    compositionGeneration &+= 1
    return compositionGeneration
  }

  private func invalidateCompositionPreparation() {
    compositionPreparationTask?.cancel()
    compositionPreparationTask = nil
    compositionGeneration &+= 1
    latestRecipeState = .unavailable
  }

  /// Marks a recipe current only if it is still the pending generation.
  private func completeRecipeInstallation(generation: UInt) {
    latestRecipeState = latestRecipeState.completing(generation: generation)
  }

  /// Pure acceptance gate shared with focused generation tests.
  nonisolated static func acceptsCompositionPreparation(
    completedGeneration: UInt,
    currentGeneration: UInt,
    completedSourceID: VideoSource.ID,
    loadedSourceID: VideoSource.ID?,
    desiredSourceID: VideoSource.ID?,
    isRenderingSuspended: Bool
  ) -> Bool {
    isRenderingSuspended == false
      && completedGeneration == currentGeneration
      && completedSourceID == loadedSourceID
      && completedSourceID == desiredSourceID
  }

  /// Invalidates a preview when recipe creation fails before preparation starts.
  func failCurrentRender(_ error: any Error) {
    invalidateCompositionPreparation()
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
    invalidateCompositionPreparation()
    if let desiredRenderRequest {
      latestRecipeState = .pending(
        generation: desiredRenderRequest.recipeGeneration
      )
    }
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
    invalidateCompositionPreparation()
    player.pause()
    isPlaying = false
    replacementSeekGeneration = nil
    stabilizationSummary = nil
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
    previewRenderer.reset()
    player.replaceCurrentItem(with: nil)
    stopObservingCurrentItem()
  }

  private func install(
    prepared: PreparedFargVideoPreviewStage,
    request: DesiredRenderRequest
  ) {
    if let summary = prepared.stabilizationSummary,
      let sourceID = loadedSource?.id
    {
      stabilizationSummary = VideoPreviewStabilizationSummary(
        sourceID: sourceID,
        value: summary
      )
    } else {
      stabilizationSummary = nil
    }
    let renderSource = VideoPreviewRenderSource.displayOriented(
      displaySize: prepared.sourceDisplaySize,
      previewRenderSize: prepared.previewRenderSize
    )
    if let item = player.currentItem,
      item.asset === prepared.asset
    {
      previewRenderer.update(
        source: renderSource,
        recipe: request.recipe,
        sourceColorInfo: request.colorInfo
      )
      if replacementSeekGeneration == itemGeneration {
        // A recipe change can arrive while the initial replacement seek is
        // still positioning this item. Keep only the latest composition and
        // install it after that seek completes.
        pendingCompositionAfterReplacementSeek =
          PendingCompositionAfterReplacementSeek(
            prepared: prepared,
            request: request
          )
        return
      }
      // Temporal mode and Stabilization changes remain on the same decoder,
      // playhead, output, and audio clock.
      item.videoComposition = prepared.videoComposition
      completeRecipeInstallation(generation: request.recipeGeneration)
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
    previewRenderer.install(
      item: item,
      source: renderSource,
      recipe: request.recipe,
      sourceColorInfo: request.colorInfo
    )
    completeRecipeInstallation(generation: request.recipeGeneration)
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
            pendingComposition.prepared.asset === item.asset
          {
            item.videoComposition =
              pendingComposition.prepared.videoComposition
            self.previewRenderer.update(
              source: .displayOriented(
                displaySize: pendingComposition.prepared.sourceDisplaySize,
                previewRenderSize: pendingComposition.prepared.previewRenderSize
              ),
              recipe: pendingComposition.request.recipe,
              sourceColorInfo: pendingComposition.request.colorInfo
            )
            self.completeRecipeInstallation(
              generation: pendingComposition.request.recipeGeneration
            )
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
