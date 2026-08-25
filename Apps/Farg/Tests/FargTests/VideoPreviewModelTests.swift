import AVFoundation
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
}
