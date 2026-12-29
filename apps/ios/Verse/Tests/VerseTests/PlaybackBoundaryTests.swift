import AVFoundation
import Testing
import VerseLibrary

@testable import Verse

@Suite("Playback at the last word")
@MainActor
struct PlaybackBoundaryTests {

  @Test
  func aPlayheadNearTheEndDoesNotTriggerReplay() {
    let player = PlayerModel()
    player.duration = 1
    for time in [0.5, 0.8, 0.999, 1] {
      player.currentTime.value = time
      #expect(player.boundaryAction(ended: false, playing: true) == nil)
      #expect(player.boundaryAction(ended: false, playing: false) == nil)
    }
    #expect(player.boundaryAction(ended: true, playing: false) == .replay(from: 0))
    player.isLoopingEnabled = false
    #expect(player.boundaryAction(ended: true, playing: false) == nil)
  }

  @Test
  func theLastSubtitleReturnsToAInsteadOfZero() {
    let player = PlayerModel()
    player.duration = 3
    player.repeatStartTime = 1.5
    player.repeatEndTime = 3
    player.currentTime.value = 2.97
    #expect(player.boundaryAction(ended: false, playing: true) == nil)
    #expect(player.boundaryAction(ended: true, playing: false) == .replay(from: 1.5))
    player.isLoopingEnabled = false
    #expect(player.boundaryAction(ended: true, playing: false) == .returnAndPause(at: 1.5))
    player.repeatEndTime = 2.9
    #expect(player.boundaryAction(ended: false, playing: true) == .returnAndPause(at: 1.5))
    #expect(player.boundaryAction(ended: false, playing: false) == nil)
  }

  @Test
  func stepModeCanStopOnTheLastWord() {
    let player = PlayerModel()
    let cue = Subtitle.Cue(id: 1, startTime: 0, endTime: 1, text: "Stop here.")
    player.duration = 1
    player.isStepModeEnabled = true
    player.cues = [cue]
    player.currentTime.value = 1
    #expect(player.boundaryAction(ended: true, playing: false) == .pauseForStep(cue))
    player.repeatStartTime = 0.2
    player.repeatEndTime = 1
    #expect(player.boundaryAction(ended: true, playing: false) == .replay(from: 0.2))
  }

  @Test
  func localEndEventsFollowTheActualItemOrRangeAndAreConsumedOnce() async throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    defer { try? FileManager.default.removeItem(at: file) }
    try makeOneSecondOfAudio(at: file)
    let local = LocalVideoPlayerController(url: file)
    local.player.isMuted = true
    let controller = PlayerController.local(local)
    try await waitFor { local.playerStatus == .readyToPlay }
    await controller.setPlaybackRate(0.75)
    for boundary in [0.8, nil] as [Double?] {
      local.setRepeatEnd(boundary)
      await controller.seek(to: 0.52)
      #expect(!controller.consumePlaybackEnd())
      await controller.play()
      try await waitFor { local.reachedEnd }
      let endTime = await controller.currentTime
      #expect(abs(endTime - (boundary ?? 1)) < 0.02)
      #expect(controller.consumePlaybackEnd())
      #expect(!controller.consumePlaybackEnd())
      #expect(controller.playbackRate == 0.75)
    }
  }

  @Test
  func naturalCompletionRestartsAtTheSelectedRateAndRespectsTheLoopSwitch() async throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).caf")
    defer { try? FileManager.default.removeItem(at: file) }
    try makeOneSecondOfAudio(at: file)
    let model = PlayerModel()
    model.localFileURL = file
    model.switchToLocal()
    defer { model.cleanup() }
    guard case .local(let local) = model.controller else {
      Issue.record("Expected local playback")
      return
    }
    local.player.isMuted = true
    try await waitFor { local.playerStatus == .readyToPlay && model.duration > 0 }
    await local.setPlaybackRate(0.75)
    await local.seek(to: 0.7)
    await local.play()
    try await waitFor { local.player.currentTime().seconds > 0.9 }
    try await waitFor { local.isPlaying && local.player.currentTime().seconds < 0.5 }
    #expect(local.player.rate == 0.75)

    model.repeatStartTime = 0.55
    model.repeatEndTime = model.duration
    try await waitFor { local.player.currentTime().seconds > 0.9 }
    try await waitFor { local.isPlaying && (0.55..<0.85).contains(local.player.currentTime().seconds) }
    #expect(local.player.rate == 0.75)

    model.isLoopingEnabled = false
    model.repeatEndTime = 0.87
    try await waitFor { !local.isPlaying && abs(local.player.currentTime().seconds - 0.55) < 0.015 }
    model.clearRepeat()
    await local.play()
    try await waitFor { !local.isPlaying && local.player.currentTime().seconds > 0.99 }
    try await Task.sleep(for: .milliseconds(250))
    #expect(!local.isPlaying)
    #expect(local.player.currentTime().seconds > 0.99)
  }

  private func waitFor(_ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while !condition() && ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    try #require(condition())
  }

  private func makeOneSecondOfAudio(at url: URL) throws {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000))
    buffer.frameLength = 16_000
    let channel = try #require(buffer.floatChannelData?[0])
    for index in 0..<16_000 {
      channel[index] = index >= 14_400 ? Float(sin(Double(index) * 0.1)) * 0.1 : 0
    }
    let file = try AVAudioFile(forWriting: url, settings: format.settings)
    try file.write(from: buffer)
  }
}
