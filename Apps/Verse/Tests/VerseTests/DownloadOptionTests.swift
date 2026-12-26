import Foundation
import Testing
@testable import YouTubeKit

@testable import Verse

/// Verifies offline choices without relying on YouTube's changing format inventory.
@Suite("Download options")
@MainActor
struct DownloadOptionTests {

  @Test
  func pairsAdaptiveVideoWithHighestBitrateAAC() throws {
    let video = try stream(itag: 137, videoCodec: "avc1.640028", bitrate: 2_000_000)
    let lowAudio = try stream(itag: 139, audioCodec: "mp4a.40.2", bitrate: 48_000)
    let highAudio = try stream(itag: 140, audioCodec: "mp4a.40.2", bitrate: 128_000)
    let options = YouTubeStreamService.downloadOptions(from: [lowAudio, video, highAudio])
    let option = try #require(options.first)
    #expect(options.count == 1)
    #expect(option.video.url == video.url)
    #expect(option.audio?.url == highAudio.url)
  }

  @Test
  func keepsProgressiveWhenAdaptiveAudioIsUnavailable() throws {
    let progressive = try stream(itag: 18, videoCodec: "avc1.42001E", audioCodec: "mp4a.40.2", bitrate: 400_000)
    let video = try stream(itag: 137, videoCodec: "avc1.640028", bitrate: 2_000_000)
    let opus = try stream(itag: 251, audioCodec: "opus", bitrate: 160_000, ext: "webm")
    let options = YouTubeStreamService.downloadOptions(from: [video, opus, progressive])
    let option = try #require(options.first)
    #expect(options.count == 1)
    #expect(option.video.url == progressive.url)
    #expect(option.audio == nil)
  }

  @Test
  func excludesUnsupportedCodecsAndKeepsOneBestOptionPerResolution() throws {
    let audio = try stream(itag: 140, audioCodec: "mp4a.40.2", bitrate: 128_000)
    let low = try stream(itag: 137, videoCodec: "avc1.640028", bitrate: 1_000_000)
    let high = try stream(itag: 137, videoCodec: "avc1.640028", bitrate: 2_000_000)
    let smaller = try stream(itag: 136, videoCodec: "avc1.4d401f", bitrate: 800_000)
    let vp9 = try stream(itag: 248, videoCodec: "vp9", bitrate: 4_000_000, ext: "webm")
    let av1 = try stream(itag: 399, videoCodec: "av01.0.08M.08", bitrate: 4_000_000)
    let options = YouTubeStreamService.downloadOptions(from: [audio, smaller, vp9, low, av1, high])
    #expect(options.map(\.video.videoResolution) == [1080, 720])
    #expect(options.map(\.video.url) == [high.url, smaller.url])
    #expect(options.allSatisfy { $0.audio?.url == audio.url })
  }

  /// YouTubeKit has no public stream initializer; use its pinned remote DTO only in tests.
  private func stream(
    itag: Int,
    videoCodec: String? = nil,
    audioCodec: String? = nil,
    bitrate: Int,
    ext: String? = nil
  ) throws -> YouTubeKit.Stream {
    try YouTubeKit.Stream(remoteStream: RemoteStream(
      url: URL(string: "https://example.com/\(UUID().uuidString)")!,
      itag: itag,
      ext: ext ?? (videoCodec == nil ? "m4a" : "mp4"),
      videoCodec: videoCodec,
      audioCodec: audioCodec,
      averageBitrate: nil,
      audioBitrate: videoCodec == nil ? bitrate : nil,
      videoBitrate: videoCodec == nil ? nil : bitrate,
      filesize: nil,
      availableInMs: nil
    ))
  }

}
