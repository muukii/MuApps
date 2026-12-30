//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

@preconcurrency import AVFoundation
import FargStabilization
import Foundation
import Observation
import StateGraph

/// Owns one clip's authored stabilization state and source analysis lifecycle.
///
/// The model retains immutable analysis after VideoToolbox resources have been
/// released. Preview and Export can therefore consume the same source-derived
/// result, while changes to authored settings only invalidate the inexpensive
/// render plan.
@MainActor
final class VideoClipStabilization: GraphObject {

  /// The mutually exclusive phases of the clip's stabilization lifecycle.
  enum State: Equatable {
    /// Stabilization is disabled and no analysis is currently running.
    case idle
    /// Source analysis is running. Progress is absent until the first frame is decoded.
    case analyzing(progress: StabilizationAssetAnalysisProgress?)
    /// Analysis for the active source is ready for Preview and Export.
    case ready
    /// Analysis failed and can be explicitly retried without changing settings.
    case failed(message: String)
    /// This process cannot create VideoToolbox motion-estimation sessions.
    case unavailable
  }

  /// An enabled, source-matched snapshot safe to put in a render recipe.
  nonisolated struct RenderConfiguration: Equatable, Sendable {
    /// The source whose analysis produced this configuration.
    let sourceID: UUID
    /// Immutable observations shared by Preview and Export.
    let analysis: StabilizationAnalysis
    /// The clip's authored smoothing, strength, and crop policy.
    let settings: StabilizationSettings
  }

  /// Performs source analysis without coupling state tests to VideoToolbox.
  typealias AnalysisOperation =
    @Sendable (
      AVAsset,
      (@Sendable (StabilizationAssetAnalysisProgress) -> Void)?
    ) async throws -> StabilizationAnalysis

  /// Whether the user has requested stabilization for this clip.
  @GraphStored private(set) var isEnabled: Bool = false

  /// The current analysis lifecycle phase.
  @GraphStored private(set) var state: State

  /// Authored settings retained independently for each clip.
  @GraphStored var settings: StabilizationSettings {
    didSet {
      guard settings != oldValue else { return }
      guard isEnabled else { return }
      guard case .ready = state else { return }
      guard let snapshot = renderConfigurationSnapshot else { return }
      publishRenderConfiguration(
        RenderConfiguration(
          sourceID: snapshot.sourceID,
          analysis: snapshot.analysis,
          settings: settings
        )
      )
    }
  }

  /// A monotonically increasing token for invalidating prepared render recipes.
  @GraphStored private(set) var renderRevision: UInt = 0

  /// The last source-matched configuration that is safe for rendering.
  ///
  /// Analysis progress is intentionally kept in ``state`` and is not read by
  /// the editor's render graph. This snapshot changes only when the renderable
  /// configuration changes, so a high-frequency progress stream cannot rebuild
  /// the preview plan.
  @GraphStored private(set) var renderConfigurationSnapshot: RenderConfiguration?

  /// The render-only node handles captured by a clip's computed input.
  var renderGraphNodes:
    (
      isEnabled: Stored<Bool>,
      configuration: Stored<RenderConfiguration?>,
      revision: Stored<UInt>
    )
  {
    ($isEnabled, $renderConfigurationSnapshot, $renderRevision)
  }

  /// Whether the clip can be rendered without silently omitting an enabled effect.
  var isReadyForRendering: Bool {
    guard isEnabled else { return true }
    switch state {
    case .ready:
      return true
    case .idle, .analyzing, .failed, .unavailable:
      return false
    }
  }

  private struct CachedAnalysis: Sendable {
    let sourceID: UUID
    let analysis: StabilizationAnalysis
  }

  @ObservationIgnored
  private let canAttemptMotionEstimation: Bool

  @ObservationIgnored
  private let analysisOperation: AnalysisOperation

  @ObservationIgnored
  private var analysisTask: Task<Void, Never>?

  @ObservationIgnored
  private var activeRequestID: UUID?

  @ObservationIgnored
  private var activeSourceID: UUID?

  @ObservationIgnored
  private var cachedAnalysis: CachedAnalysis?

  /// Creates the live model used by application clips.
  convenience init(settings: StabilizationSettings = .standard) {
    self.init(
      settings: settings,
      canAttemptMotionEstimation: StabilizationAvailability
        .canAttemptMotionEstimation,
      analysisOperation: { asset, progress in
        try await StabilizationAssetAnalyzer(configuration: .standard)
          .analyze(asset: asset, progress: progress)
      }
    )
  }

  /// Creates a model with an injectable analyzer and platform capability.
  ///
  /// Tests use this initializer so Simulator runs never create a VideoToolbox
  /// motion-estimation session.
  init(
    settings: StabilizationSettings = .standard,
    canAttemptMotionEstimation: Bool,
    analysisOperation: @escaping AnalysisOperation
  ) {
    self.settings = settings
    self.canAttemptMotionEstimation = canAttemptMotionEstimation
    self.analysisOperation = analysisOperation
    self.state = canAttemptMotionEstimation ? .idle : .unavailable
    self.renderConfigurationSnapshot = nil
  }

  deinit {
    // The editor normally clears every clip explicitly, but SwiftUI may release
    // a retained session through a non-interactive path. Do not let its asset
    // reader and VideoToolbox work outlive the clip state owner in that case.
    analysisTask?.cancel()
  }

  /// Enables stabilization and begins analysis for a renderable clip source.
  ///
  /// A completed result is reused only when it belongs to the same source.
  func enable(for source: VideoSource) {
    guard canAttemptMotionEstimation else {
      isEnabled = false
      state = .unavailable
      renderConfigurationSnapshot = nil
      return
    }

    if isEnabled, activeSourceID == source.id {
      switch state {
      case .analyzing, .ready:
        return
      case .idle, .failed, .unavailable:
        break
      }
    }

    isEnabled = true
    activeSourceID = source.id

    if let cachedAnalysis, cachedAnalysis.sourceID == source.id {
      cancelActiveAnalysis()
      state = .ready
      publishRenderConfiguration(
        RenderConfiguration(
          sourceID: source.id,
          analysis: cachedAnalysis.analysis,
          settings: settings
        )
      )
      return
    }

    startAnalysis(for: source)
  }

  /// Disables stabilization and cancels analysis while retaining a ready cache.
  func disable() {
    guard isEnabled || analysisTask != nil else { return }
    let hadInstalledEffect: Bool = {
      guard isEnabled else { return false }
      guard case .ready = state else { return false }
      return true
    }()
    isEnabled = false
    activeSourceID = nil
    cancelActiveAnalysis()
    state = canAttemptMotionEstimation ? .idle : .unavailable
    if hadInstalledEffect {
      withGraphTransaction {
        renderConfigurationSnapshot = nil
        renderRevision &+= 1
      }
    } else {
      renderConfigurationSnapshot = nil
    }
  }

  /// Retries a failed source analysis without replacing authored settings.
  func retry(for source: VideoSource) {
    guard isEnabled, canAttemptMotionEstimation else { return }
    switch state {
    case .failed:
      activeSourceID = source.id
      startAnalysis(for: source)
    case .idle, .analyzing, .ready, .unavailable:
      return
    }
  }

  /// Returns the enabled render snapshot only when it matches the given source.
  func renderConfiguration(for sourceID: UUID) -> RenderConfiguration? {
    guard isEnabled else { return nil }
    guard renderConfigurationSnapshot?.sourceID == sourceID else {
      return nil
    }
    return renderConfigurationSnapshot
  }

  /// Cancels work and releases source-derived state before the clip is removed.
  func clearForRemoval() {
    let hadInstalledEffect: Bool = {
      guard isEnabled else { return false }
      guard case .ready = state else { return false }
      return true
    }()
    isEnabled = false
    activeSourceID = nil
    cancelActiveAnalysis()
    cachedAnalysis = nil
    state = canAttemptMotionEstimation ? .idle : .unavailable
    if hadInstalledEffect {
      withGraphTransaction {
        renderConfigurationSnapshot = nil
        renderRevision &+= 1
      }
    } else {
      renderConfigurationSnapshot = nil
    }
  }

  private func startAnalysis(for source: VideoSource) {
    cancelActiveAnalysis()
    if cachedAnalysis?.sourceID != source.id {
      cachedAnalysis = nil
    }

    let requestID = UUID()
    activeRequestID = requestID
    state = .analyzing(progress: nil)
    renderConfigurationSnapshot = nil

    let analysisOperation = self.analysisOperation
    let updateProgress:
      @MainActor @Sendable (
        StabilizationAssetAnalysisProgress
      ) -> Void = { [weak self] progress in
        guard let self, self.activeRequestID == requestID else { return }
        guard case .analyzing(let currentProgress) = self.state else { return }
        guard
          currentProgress.map({ progress.completedFrameCount >= $0.completedFrameCount }) ?? true
        else { return }
        self.state = .analyzing(progress: progress)
      }
    let progressCoalescer = StabilizationProgressCoalescer()
    let relayProgress:
      @Sendable (
        StabilizationAssetAnalysisProgress
      ) -> Void = { progress in
        guard progressCoalescer.shouldPublish(progress) else { return }
        Task { @MainActor in
          updateProgress(progress)
        }
      }

    // `@concurrent` keeps synchronous reader/converter work off MainActor under
    // approachable concurrency. Bounded native admission controls media pressure;
    // utility priority additionally favors live Preview.
    analysisTask = Task(priority: .utility) { @concurrent [weak self, relayProgress] in
      do {
        let analysis = try await analysisOperation(
          source.asset,
          relayProgress
        )
        try Task.checkCancellation()
        await MainActor.run {
          if let finalProgress = progressCoalescer.latestPublishedProgress {
            // The final callback may still be queued behind this continuation.
            // Install it synchronously before the model transitions to ready.
            updateProgress(finalProgress)
          }
          guard
            let self,
            self.isEnabled,
            self.activeRequestID == requestID,
            self.activeSourceID == source.id
          else {
            return
          }
          self.cachedAnalysis = CachedAnalysis(
            sourceID: source.id,
            analysis: analysis
          )
          self.activeRequestID = nil
          self.analysisTask = nil
          self.state = .ready
          self.publishRenderConfiguration(
            RenderConfiguration(
              sourceID: source.id,
              analysis: analysis,
              settings: self.settings
            )
          )
        }
      } catch is CancellationError {
        return
      } catch {
        let message = error.localizedDescription
        await MainActor.run {
          guard let self, self.activeRequestID == requestID else { return }
          self.activeRequestID = nil
          self.analysisTask = nil
          self.state = .failed(message: message)
        }
      }
    }
  }

  private func cancelActiveAnalysis() {
    activeRequestID = nil
    analysisTask?.cancel()
    analysisTask = nil
  }

  /// Publishes a complete render snapshot and its invalidation token together.
  ///
  /// Preview observes both values through ``VideoClipRenderInput``. Keeping
  /// them in one graph transaction prevents an intermediate plan from being
  /// compiled with a new analysis but an old revision.
  private func publishRenderConfiguration(
    _ configuration: RenderConfiguration
  ) {
    withGraphTransaction {
      renderConfigurationSnapshot = configuration
      renderRevision &+= 1
    }
  }
}

/// Coalesces HFR analysis progress before scheduling work on `MainActor`.
nonisolated final class StabilizationProgressCoalescer: @unchecked Sendable {
  private let lock = NSLock()
  private var lastPublishedProgress: StabilizationAssetAnalysisProgress?

  var latestPublishedProgress: StabilizationAssetAnalysisProgress? {
    lock.withLock { lastPublishedProgress }
  }

  func shouldPublish(_ progress: StabilizationAssetAnalysisProgress) -> Bool {
    lock.withLock {
      if let lastPublishedProgress {
        guard
          progress.completedFrameCount >= lastPublishedProgress.completedFrameCount,
          progress.fractionCompleted >= lastPublishedProgress.fractionCompleted
        else {
          return false
        }
        guard
          progress.fractionCompleted >= 1
            || progress.fractionCompleted
              - lastPublishedProgress.fractionCompleted >= 0.005
        else {
          return false
        }
      }
      lastPublishedProgress = progress
      return true
    }
  }
}
