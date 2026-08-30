import AVFoundation
import Foundation
import Testing

@testable import Farg

/// Verifies transport and still-capture state owned by the editor preview model.
@Suite("Video preview playback")
@MainActor
struct VideoPreviewModelTests {

  @Test
  func startsMutedAndKeepsMuteStateSynchronizedWithPlayer() {
    let model = VideoPreviewModel()

    #expect(model.isMuted)
    #expect(model.player.isMuted)

    model.toggleMute()

    #expect(model.isMuted == false)
    #expect(model.player.isMuted == false)

    model.toggleMute()

    #expect(model.isMuted)
    #expect(model.player.isMuted)
  }

  @Test
  func frameCaptureAcceptsOnlyFiniteNonnegativeTimes() {
    #expect(VideoPreviewModel.canCaptureFrame(at: .zero))
    #expect(
      VideoPreviewModel.canCaptureFrame(
        at: CMTime(seconds: 1.25, preferredTimescale: 600)
      )
    )

    #expect(VideoPreviewModel.canCaptureFrame(at: .invalid) == false)
    #expect(VideoPreviewModel.canCaptureFrame(at: .indefinite) == false)
    #expect(
      VideoPreviewModel.canCaptureFrame(
        at: CMTime(seconds: -0.25, preferredTimescale: 600)
      ) == false
    )
  }

  @Test
  nonisolated func sourceReplacementPreservesPlaybackIntent() {
    #expect(
      VideoPreviewModel.shouldRequestPlaybackAfterLoadingSource(
        hasLoadedSource: false,
        isPlaybackRequested: false
      )
    )
    #expect(
      VideoPreviewModel.shouldRequestPlaybackAfterLoadingSource(
        hasLoadedSource: true,
        isPlaybackRequested: true
      )
    )
    #expect(
      VideoPreviewModel.shouldRequestPlaybackAfterLoadingSource(
        hasLoadedSource: true,
        isPlaybackRequested: false
      ) == false
    )
  }

  @Test
  nonisolated func compositionPreparationAcceptsOnlyTheLatestSourceGeneration() {
    let sourceID = UUID()
    let otherSourceID = UUID()

    #expect(
      VideoPreviewModel.acceptsCompositionPreparation(
        completedGeneration: 4,
        currentGeneration: 4,
        completedSourceID: sourceID,
        loadedSourceID: sourceID,
        desiredSourceID: sourceID,
        isRenderingSuspended: false
      )
    )
    #expect(
      VideoPreviewModel.acceptsCompositionPreparation(
        completedGeneration: 3,
        currentGeneration: 4,
        completedSourceID: sourceID,
        loadedSourceID: sourceID,
        desiredSourceID: sourceID,
        isRenderingSuspended: false
      ) == false
    )
    #expect(
      VideoPreviewModel.acceptsCompositionPreparation(
        completedGeneration: 4,
        currentGeneration: 4,
        completedSourceID: sourceID,
        loadedSourceID: otherSourceID,
        desiredSourceID: sourceID,
        isRenderingSuspended: false
      ) == false
    )
    #expect(
      VideoPreviewModel.acceptsCompositionPreparation(
        completedGeneration: 4,
        currentGeneration: 4,
        completedSourceID: sourceID,
        loadedSourceID: sourceID,
        desiredSourceID: otherSourceID,
        isRenderingSuspended: false
      ) == false
    )
    #expect(
      VideoPreviewModel.acceptsCompositionPreparation(
        completedGeneration: 4,
        currentGeneration: 4,
        completedSourceID: sourceID,
        loadedSourceID: sourceID,
        desiredSourceID: sourceID,
        isRenderingSuspended: true
      ) == false
    )
  }

  @Test
  nonisolated func latestRecipeReadinessRejectsAStaleCompletion() {
    var state = VideoPreviewRecipeState.pending(generation: 8)

    #expect(state.isReady == false)
    #expect(state.pendingGeneration == 8)

    state = state.completing(generation: 7)

    #expect(state == .pending(generation: 8))
    #expect(state.isReady == false)

    state = state.completing(generation: 8)

    #expect(state == .ready(generation: 8))
    #expect(state.isReady)

    state = state.completing(generation: 7)

    #expect(state == .ready(generation: 8))

    state = .pending(generation: 9)

    #expect(state.isReady == false)

    state = .unavailable
    state = state.completing(generation: 9)

    #expect(state == .unavailable)
    #expect(state.isReady == false)
  }
}
