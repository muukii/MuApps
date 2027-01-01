//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AVFoundation
import CoreGraphics
import CoreMedia
import FargStabilization
import Testing

@testable import Farg
@testable import FargMedia

@Suite("Farg Stabilization integration")
struct FargStabilizationIntegrationTests {

  @Test
  func fargUsesOnePercentAdaptiveCropResolution() {
    #expect(
      FargVideoRenderPipeline.stabilizationCropPolicy
        == .attenuateStrength(step: 0.01)
    )
  }

  @Test
  func cropLimitedSummaryReportsTheAppliedStrength() throws {
    let resolution = try StabilizationPlanner().makeResolvedPlan(
      from: makeCropLimitedAnalysis(),
      cropPolicy: FargVideoRenderPipeline.stabilizationCropPolicy
    )
    let summary = FargStabilizationPlanSummary(resolution)

    #expect(summary.requestedStrength == 1)
    #expect(summary.isCropLimited)
    #expect(summary.minimumAppliedStrength >= 0)
    #expect(summary.minimumAppliedStrength < summary.requestedStrength)
  }

  @Test
  func opticalFlowGridRetainsNonzeroSourceStartAnd120FPSCadence() throws {
    let start = CMTime(value: 360, timescale: 120)
    let frameDuration = CMTime(value: 1, timescale: 120)
    let times = try FargVideoRenderPipeline.fixedCadenceSourceTimes(
      timeRange: CMTimeRange(
        start: start,
        duration: CMTime(value: 4, timescale: 120)
      ),
      frameDuration: frameDuration
    )

    #expect(
      times
        == [
          start,
          start + frameDuration,
          start + CMTimeMultiply(frameDuration, multiplier: 2),
          start + CMTimeMultiply(frameDuration, multiplier: 3),
        ]
    )
  }

  @Test
  func fixedCadenceRejectsANonAdvancingFrameDuration() {
    #expect(throws: FargVideoRenderPipelineError.invalidStabilizationCadence) {
      try FargVideoRenderPipeline.fixedCadenceSourceTimes(
        timeRange: CMTimeRange(
          start: .zero,
          duration: CMTime(value: 1, timescale: 30)
        ),
        frameDuration: .zero
      )
    }
  }

  @Test
  @MainActor
  func batchRecipesSnapshotIndependentClipAnalysisAndStrength() async throws {
    let firstSource = makeSource()
    let secondSource = makeSource()
    let analysis = try makeAnalysis()
    let firstStabilization = makeStabilization(
      strength: 0.25,
      analysis: analysis
    )
    let secondStabilization = makeStabilization(
      strength: 0.75,
      analysis: analysis
    )
    let firstClip = VideoClip(
      source: firstSource,
      displayName: "First",
      colorInfo: .sdrRec709,
      stabilization: firstStabilization
    )
    let secondClip = VideoClip(
      source: secondSource,
      displayName: "Second",
      colorInfo: .sdrRec709,
      stabilization: secondStabilization
    )
    let model = EditorViewModel(
      library: LUTLibrary(),
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: [firstClip, secondClip]
    )

    firstStabilization.enable(for: firstSource)
    secondStabilization.enable(for: secondSource)
    await waitUntil {
      firstStabilization.isReadyForRendering
        && secondStabilization.isReadyForRendering
    }

    let firstRecipe = try model.makeRenderRecipe(for: firstClip)
    let secondRecipe = try model.makeRenderRecipe(for: secondClip)

    #expect(model.areReadyClipsPreparedForExport)
    #expect(firstRecipe.stabilization?.analysis == analysis)
    #expect(firstRecipe.stabilization?.settings.strength == 0.25)
    #expect(secondRecipe.stabilization?.analysis == analysis)
    #expect(secondRecipe.stabilization?.settings.strength == 0.75)

    secondStabilization.disable()

    let disabledRecipe = try model.makeRenderRecipe(for: secondClip)
    #expect(disabledRecipe.stabilization == nil)
  }

  @Test
  @MainActor
  func previewOmitsPendingAnalysisWhileExportRequiresIt() throws {
    let source = makeSource()
    let stabilization = VideoClipStabilization(
      canAttemptMotionEstimation: true,
      analysisOperation: { _, _ in
        throw CancellationError()
      }
    )
    let clip = VideoClip(
      source: source,
      displayName: "Pending",
      colorInfo: .sdrRec709,
      stabilization: stabilization
    )
    let model = EditorViewModel(
      library: LUTLibrary(),
      defaultVideoFolder: DefaultVideoFolderStore(),
      previewSamples: LUTPreviewSampleLibrary(),
      initialClips: [clip]
    )

    stabilization.enable(for: source)

    let previewRecipe = try model.makeRenderRecipe(for: clip)
    #expect(previewRecipe.stabilization == nil)
    #expect(model.areReadyClipsPreparedForExport == false)

    do {
      _ = try model.makeRenderRecipe(
        for: clip,
        requiresReadyStabilization: true
      )
      Issue.record("Export must not omit enabled pending Stabilization.")
    } catch {
      #expect(error.localizedDescription.contains("finish analyzing"))
    }

    stabilization.disable()
  }

  @MainActor
  private func makeStabilization(
    strength: Double,
    analysis: StabilizationAnalysis
  ) -> VideoClipStabilization {
    VideoClipStabilization(
      settings: StabilizationSettings(strength: strength),
      canAttemptMotionEstimation: true,
      analysisOperation: { _, _ in analysis }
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
    try StabilizationAnalysis(
      sourceDisplaySize: CGSize(width: 1_920, height: 1_080),
      timeRange: CMTimeRange(
        start: .zero,
        duration: CMTime(value: 1, timescale: 30)
      ),
      observations: [
        try StabilizationMotionObservation(
          referenceTime: .zero,
          presentationTime: .zero,
          referenceToCurrentTransform: .identity,
          confidence: 1,
          pathBoundaryReason: .initialFrame
        )
      ]
    )
  }

  private func makeCropLimitedAnalysis() throws -> StabilizationAnalysis {
    let times = [
      CMTime.zero,
      CMTime(value: 1, timescale: 10),
      CMTime(value: 2, timescale: 10),
    ]
    let positions = [0.0, 0.25, 0]
    let observations = try positions.indices.map { index in
      let translation = index == 0 ? 0 : positions[index] - positions[index - 1]
      return try StabilizationMotionObservation(
        referenceTime: index == 0 ? times[index] : times[index - 1],
        presentationTime: times[index],
        referenceToCurrentTransform: try StabilizationSimilarityTransform(
          translation: CGPoint(x: translation, y: 0)
        ),
        confidence: 1,
        pathBoundaryReason: index == 0 ? .initialFrame : nil
      )
    }
    return try StabilizationAnalysis(
      sourceDisplaySize: CGSize(width: 1_920, height: 1_080),
      timeRange: CMTimeRange(
        start: .zero,
        duration: CMTime(value: 3, timescale: 10)
      ),
      observations: observations
    )
  }

  @MainActor
  private func waitUntil(
    _ condition: @MainActor () -> Bool
  ) async {
    for _ in 0..<10_000 {
      guard condition() == false else { return }
      await Task.yield()
    }
    Issue.record("Timed out waiting for Stabilization analysis.")
  }
}
