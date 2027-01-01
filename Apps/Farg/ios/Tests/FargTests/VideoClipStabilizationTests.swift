//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreMedia
import FargStabilization
import Foundation
import StateGraph
import Testing

@testable import Farg
@testable import FargMedia

@Suite("Per-clip stabilization state")
@MainActor
struct VideoClipStabilizationTests {

  @Test
  func clipRetainsOneInjectedStateOwner() {
    let stabilization = makeModel(
      analysisOperation: { _, _ in
        Issue.record("Analysis should not start during clip construction.")
        throw CancellationError()
      }
    )
    let clip = VideoClip(
      source: makeSource(),
      displayName: "Clip",
      colorInfo: .sdrRec709,
      stabilization: stabilization
    )

    #expect(clip.stabilization === stabilization)
    #expect(stabilization.isEnabled == false)
    #expect(stabilization.isReadyForRendering)
    switch stabilization.state {
    case .idle:
      break
    case .analyzing, .ready, .failed, .unavailable:
      Issue.record("An available model should begin idle.")
    }
  }

  @Test
  func renderInputTracksPreparedStabilizationConfiguration() async throws {
    let analysis = try makeAnalysis()
    let operation = ControlledAnalysisOperation()
    let source = makeSource()
    let stabilization = makeModel(
      analysisOperation: { _, progress in
        try await operation.run(progress: progress)
      }
    )
    let clip = VideoClip(
      source: source,
      displayName: "Clip",
      colorInfo: .sdrRec709,
      stabilization: stabilization
    )
    var observedInputs: [VideoClipRenderInput] = []

    let subscription = withGraphTracking {
      withGraphTrackingMap(
        { clip.renderInput },
        onChange: { observedInputs.append($0) }
      )
    }
    defer { subscription.cancel() }

    stabilization.enable(for: source)
    await operation.waitUntilStarted(count: 1)
    await operation.succeed(with: analysis)
    await waitUntil {
      if case .ready = stabilization.state {
        return true
      }
      return false
    }

    await waitUntil {
      observedInputs.last?.stabilizationRenderRevision == 1
    }
    let input = try #require(observedInputs.last)
    #expect(input.stabilizationIsEnabled)
    #expect(input.stabilizationConfiguration?.sourceID == source.id)
    #expect(input.stabilizationConfiguration?.analysis == analysis)
    #expect(input.stabilizationRenderRevision == 1)
  }

  @Test
  func unavailablePlatformRefusesToEnableWithoutCallingAnalyzer() async {
    let operation = ControlledAnalysisOperation()
    let source = makeSource()
    let model = VideoClipStabilization(
      canAttemptMotionEstimation: false,
      analysisOperation: { _, progress in
        try await operation.run(progress: progress)
      }
    )

    model.enable(for: source)
    await Task.yield()

    #expect(model.isEnabled == false)
    #expect(model.isReadyForRendering)
    #expect(await operation.callCount == 0)
    switch model.state {
    case .unavailable:
      break
    case .idle, .analyzing, .ready, .failed:
      Issue.record("An unavailable platform should remain unavailable.")
    }
  }

  @Test
  func readyAnalysisIsReusedWhileSettingsOnlyInvalidateInstalledRendering() async throws {
    let analysis = try makeAnalysis()
    let operation = ControlledAnalysisOperation()
    let source = makeSource()
    let model = makeModel(
      analysisOperation: { _, progress in
        try await operation.run(progress: progress)
      }
    )

    model.enable(for: source)
    #expect(model.renderRevision == 0)
    #expect(model.isReadyForRendering == false)
    await operation.waitUntilStarted(count: 1)
    await waitUntil {
      guard case .analyzing(let progress) = model.state else { return false }
      return progress?.completedFrameCount == 1
    }

    await operation.succeed(with: analysis)
    await waitUntil {
      guard case .ready = model.state else { return false }
      return true
    }

    #expect(model.renderRevision == 1)
    #expect(model.isReadyForRendering)
    let initialConfiguration = try #require(
      model.renderConfiguration(for: source.id)
    )
    #expect(initialConfiguration.analysis == analysis)

    model.settings.strength = 0.4

    #expect(model.renderRevision == 2)
    #expect(await operation.callCount == 1)
    let adjustedConfiguration = try #require(
      model.renderConfiguration(for: source.id)
    )
    #expect(adjustedConfiguration.settings.strength == 0.4)

    model.disable()
    #expect(model.renderRevision == 3)
    #expect(model.renderConfiguration(for: source.id) == nil)

    model.settings.smoothingRadius = 0.8
    #expect(model.renderRevision == 3)

    model.enable(for: source)
    #expect(model.renderRevision == 4)
    #expect(await operation.callCount == 1)
    let reusedConfiguration = try #require(
      model.renderConfiguration(for: source.id)
    )
    #expect(reusedConfiguration.settings.smoothingRadius == 0.8)

    model.enable(for: source)
    #expect(model.renderRevision == 4)
    #expect(await operation.callCount == 1)
  }

  @Test
  func disablingInitialAnalysisCancelsWithoutInvalidatingPreview() async {
    let operation = ControlledAnalysisOperation()
    let source = makeSource()
    let model = makeModel(
      analysisOperation: { _, progress in
        try await operation.run(progress: progress)
      }
    )

    model.enable(for: source)
    await operation.waitUntilStarted(count: 1)
    model.disable()
    await operation.waitUntilCancelled(count: 1)

    #expect(model.isEnabled == false)
    #expect(model.renderRevision == 0)
    #expect(model.renderConfiguration(for: source.id) == nil)
    switch model.state {
    case .idle:
      break
    case .analyzing, .ready, .failed, .unavailable:
      Issue.record("Disabling an available model should restore idle state.")
    }
  }

  @Test
  func releasingStateOwnerCancelsActiveAnalysis() async {
    let operation = ControlledAnalysisOperation()
    let source = makeSource()
    var model: VideoClipStabilization? = makeModel(
      analysisOperation: { _, progress in
        try await operation.run(progress: progress)
      }
    )
    weak let releasedModel = model

    model?.enable(for: source)
    await operation.waitUntilStarted(count: 1)
    model = nil
    await operation.waitUntilCancelled(count: 1)

    #expect(releasedModel == nil)
    #expect(await operation.cancellationCount == 1)
  }

  @Test
  func failedAnalysisRetriesWithoutLosingAuthoredSettings() async throws {
    let analysis = try makeAnalysis()
    let operation = ControlledAnalysisOperation()
    let source = makeSource()
    let model = makeModel(
      settings: StabilizationSettings(strength: 0.65),
      analysisOperation: { _, progress in
        try await operation.run(progress: progress)
      }
    )

    model.enable(for: source)
    await operation.waitUntilStarted(count: 1)
    await operation.fail(with: TestAnalysisError())
    await waitUntil {
      guard case .failed = model.state else { return false }
      return true
    }

    #expect(model.isEnabled)
    #expect(model.isReadyForRendering == false)
    #expect(model.renderRevision == 0)
    switch model.state {
    case .failed(let message):
      #expect(message == "Synthetic analysis failure")
    case .idle, .analyzing, .ready, .unavailable:
      Issue.record("The synthetic analyzer should publish its failure.")
    }

    model.retry(for: source)
    await operation.waitUntilStarted(count: 2)
    await operation.succeed(with: analysis)
    await waitUntil {
      guard case .ready = model.state else { return false }
      return true
    }

    #expect(model.renderRevision == 1)
    let configuration = try #require(
      model.renderConfiguration(for: source.id)
    )
    #expect(configuration.settings.strength == 0.65)
  }

  @Test
  func removalClearsCachedAnalysisAndForcesARealReanalysis() async throws {
    let analysis = try makeAnalysis()
    let operation = ControlledAnalysisOperation()
    let source = makeSource()
    let model = makeModel(
      analysisOperation: { _, progress in
        try await operation.run(progress: progress)
      }
    )

    model.enable(for: source)
    await operation.waitUntilStarted(count: 1)
    await operation.succeed(with: analysis)
    await waitUntil {
      guard case .ready = model.state else { return false }
      return true
    }

    model.clearForRemoval()

    #expect(model.isEnabled == false)
    #expect(model.renderRevision == 2)
    #expect(model.renderConfiguration(for: source.id) == nil)

    model.enable(for: source)
    await operation.waitUntilStarted(count: 2)
    #expect(model.renderRevision == 2)
    #expect(model.isReadyForRendering == false)

    model.clearForRemoval()
    await operation.waitUntilCancelled(count: 1)
  }

  @Test
  func progressIsCoalescedBeforeMainActorWhileTerminalCountIsPreserved() {
    let coalescer = StabilizationProgressCoalescer()

    #expect(
      coalescer.shouldPublish(
        .init(completedFrameCount: 1, estimatedFrameCount: 100, fractionCompleted: 0.1)
      )
    )
    #expect(
      coalescer.shouldPublish(
        .init(completedFrameCount: 2, estimatedFrameCount: 100, fractionCompleted: 0.102)
      ) == false
    )
    #expect(
      coalescer.shouldPublish(
        .init(completedFrameCount: 3, estimatedFrameCount: 100, fractionCompleted: 0.106)
      )
    )
    #expect(
      coalescer.shouldPublish(
        .init(completedFrameCount: 2, estimatedFrameCount: 100, fractionCompleted: 0.2)
      ) == false
    )
    #expect(
      coalescer.shouldPublish(
        .init(completedFrameCount: 97, estimatedFrameCount: 100, fractionCompleted: 1)
      )
    )
  }

  private func makeModel(
    settings: StabilizationSettings = .standard,
    analysisOperation: @escaping VideoClipStabilization.AnalysisOperation
  ) -> VideoClipStabilization {
    VideoClipStabilization(
      settings: settings,
      canAttemptMotionEstimation: true,
      analysisOperation: analysisOperation
    )
  }

  private func makeSource() -> VideoSource {
    VideoSource(
      appOwnedURL: FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
        .appendingPathExtension("mov")
    )
  }

  private func makeAnalysis() throws -> StabilizationAnalysis {
    let observation = try StabilizationMotionObservation(
      referenceTime: .zero,
      presentationTime: .zero,
      referenceToCurrentTransform: .identity,
      confidence: 1,
      pathBoundaryReason: .initialFrame
    )
    return try StabilizationAnalysis(
      sourceDisplaySize: CGSize(width: 1_920, height: 1_080),
      timeRange: CMTimeRange(
        start: .zero,
        duration: CMTime(seconds: 1, preferredTimescale: 600)
      ),
      observations: [observation]
    )
  }

  private func waitUntil(
    _ condition: @MainActor () -> Bool
  ) async {
    for _ in 0..<10_000 {
      guard condition() == false else { return }
      await Task.yield()
    }
    Issue.record("Timed out waiting for stabilization state.")
  }
}

/// Holds one fake analysis call until the test resolves or cancels it.
private actor ControlledAnalysisOperation {

  private(set) var callCount = 0
  private(set) var cancellationCount = 0
  private var continuation: CheckedContinuation<StabilizationAnalysis, any Error>?
  private var startWaiters: [Int: CheckedContinuation<Void, Never>] = [:]
  private var cancellationWaiters: [Int: CheckedContinuation<Void, Never>] = [:]

  func run(
    progress: (@Sendable (StabilizationAssetAnalysisProgress) -> Void)?
  ) async throws -> StabilizationAnalysis {
    callCount += 1
    startWaiters.removeValue(forKey: callCount)?.resume()
    progress?(
      StabilizationAssetAnalysisProgress(
        completedFrameCount: 1,
        estimatedFrameCount: 2,
        fractionCompleted: 0.5
      )
    )

    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        precondition(self.continuation == nil)
        self.continuation = continuation
      }
    } onCancel: {
      Task {
        await self.cancelActiveCall()
      }
    }
  }

  func waitUntilStarted(count: Int) async {
    guard callCount < count else { return }
    await withCheckedContinuation { continuation in
      precondition(startWaiters[count] == nil)
      startWaiters[count] = continuation
    }
  }

  func waitUntilCancelled(count: Int) async {
    guard cancellationCount < count else { return }
    await withCheckedContinuation { continuation in
      precondition(cancellationWaiters[count] == nil)
      cancellationWaiters[count] = continuation
    }
  }

  func succeed(with analysis: StabilizationAnalysis) {
    continuation?.resume(returning: analysis)
    continuation = nil
  }

  func fail(with error: any Error) {
    continuation?.resume(throwing: error)
    continuation = nil
  }

  private func cancelActiveCall() {
    cancellationCount += 1
    continuation?.resume(throwing: CancellationError())
    continuation = nil
    cancellationWaiters.removeValue(forKey: cancellationCount)?.resume()
  }
}

/// A deterministic localized failure used to verify retry presentation state.
private struct TestAnalysisError: LocalizedError, Sendable {
  var errorDescription: String? {
    "Synthetic analysis failure"
  }
}
