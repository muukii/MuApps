import AVFoundation
import Testing

@testable import Verse

/// Exercises real passthrough export, including sample preservation and unsuccessful runs.
@Suite("MP4 assembly")
@MainActor
struct MP4AssemblerTests {

  @Test
  func preservesVideoSamplesAndAddsAudio() async throws {
    let directory = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let video = directory.appendingPathComponent("video.mp4")
    let audio = directory.appendingPathComponent("audio.m4a")
    let output = directory.appendingPathComponent("output.mp4")
    try await makeVideo(at: video)
    try makeAudio(at: audio)

    try await MP4Assembler.assemble(video: video, audio: audio, output: output)

    let asset = AVURLAsset(url: output)
    let videoTracks = try await asset.loadTracks(withMediaType: .video)
    let audioTracks = try await asset.loadTracks(withMediaType: .audio)
    #expect(videoTracks.count == 1)
    #expect(audioTracks.count == 1)
    let track = try #require(videoTracks.first)
    #expect(try await track.load(.naturalSize) == CGSize(width: 160, height: 90))
    #expect(abs(try await asset.load(.duration).seconds - 1) < 0.1)
    #expect(try await encodedSamples(at: video, type: .video) == encodedSamples(at: output, type: .video))
    let audioData = try await encodedSamples(at: output, type: .audio)
    #expect(!audioData.isEmpty)
    #expect(try await encodedSamples(at: audio, type: .audio).starts(with: audioData))
  }

  @Test
  func fragmentedMovieDoesNotExtendItsLastFrame() async throws {
    let directory = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let video = directory.appendingPathComponent("fragmented.mp4")
    let audio = directory.appendingPathComponent("audio.m4a")
    let output = directory.appendingPathComponent("output.mp4")
    try await makeVideo(at: video, fragmented: true)
    try makeAudio(at: audio)

    // YouTube's fragmented files declare the full duration in mvhd. Some AVFoundation
    // versions add fragment durations to this value when reporting the track range.
    var data = try Data(contentsOf: video)
    let type = try #require(data.range(of: Data("mvhd".utf8)))
    let payload = type.upperBound
    #expect(data[payload] == 0)
    let scale = data[(payload + 12)..<(payload + 16)].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    var oneSecond = scale.bigEndian
    withUnsafeBytes(of: &oneSecond) { data.replaceSubrange((payload + 16)..<(payload + 20), with: $0) }
    try data.write(to: video)

    try await MP4Assembler.assemble(video: video, audio: audio, output: output)
    let asset = AVURLAsset(url: output)
    #expect(abs(try await asset.load(.duration).seconds - 1) < 0.01)
    #expect(try await encodedSamples(at: video, type: .video) == encodedSamples(at: output, type: .video))
  }

  @Test
  func missingAudioDoesNotPublishOutput() async throws {
    let directory = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let video = directory.appendingPathComponent("video.mp4")
    let output = directory.appendingPathComponent("output.mp4")
    try await makeVideo(at: video)
    await #expect(throws: MP4Assembler.AssemblyError.self) {
      try await MP4Assembler.assemble(video: video, audio: video, output: output)
    }
    #expect(!FileManager.default.fileExists(atPath: output.path))
  }

  @Test
  func cancellationDoesNotCreateOutput() async throws {
    let directory = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let output = directory.appendingPathComponent("output.mp4")
    let task = Task { @MainActor in
      try await MP4Assembler.assemble(video: output, audio: output, output: output)
    }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(!FileManager.default.fileExists(atPath: output.path))
  }

  @Test
  func existingOutputIsPreserved() async throws {
    let directory = try makeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let output = directory.appendingPathComponent("output.mp4")
    let original = Data("existing file".utf8)
    try original.write(to: output)
    await #expect(throws: CocoaError.self) {
      try await MP4Assembler.assemble(video: output, audio: output, output: output)
    }
    #expect(try Data(contentsOf: output) == original)
  }

  private func makeDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  private func makeAudio(at url: URL) throws {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100))
    buffer.frameLength = 44_100
    let channel = try #require(buffer.floatChannelData?[0])
    for index in 0..<44_100 {
      channel[index] = Float(sin(Double(index) * 440 * 2 * .pi / 44_100)) * 0.1
    }
    let file = try AVAudioFile(forWriting: url, settings: [
      AVFormatIDKey: kAudioFormatMPEG4AAC,
      AVSampleRateKey: 44_100,
      AVNumberOfChannelsKey: 1,
      AVEncoderBitRateKey: 64_000,
    ])
    try file.write(from: buffer)
  }

  private func makeVideo(at url: URL, fragmented: Bool = false) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: fragmented ? .mov : .mp4)
    if fragmented {
      writer.movieFragmentInterval = CMTime(value: 1, timescale: 5)
    }
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: 160,
      AVVideoHeightKey: 90,
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
    writer.add(input)
    #expect(writer.startWriting())
    writer.startSession(atSourceTime: .zero)
    var pixelBuffer: CVPixelBuffer?
    #expect(CVPixelBufferCreate(kCFAllocatorDefault, 160, 90, kCVPixelFormatType_32ARGB, nil, &pixelBuffer) == kCVReturnSuccess)
    let buffer = try #require(pixelBuffer)
    CVPixelBufferLockBaseAddress(buffer, [])
    memset(CVPixelBufferGetBaseAddress(buffer), 0, CVPixelBufferGetDataSize(buffer))
    CVPixelBufferUnlockBaseAddress(buffer, [])
    for frame in 0..<10 {
      while !input.isReadyForMoreMediaData {
        try Task.checkCancellation()
        if let error = writer.error { throw error }
        try await Task.sleep(for: .milliseconds(1))
      }
      #expect(adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 10)))
    }
    writer.endSession(atSourceTime: CMTime(value: 1, timescale: 1))
    input.markAsFinished()
    await writer.finishWriting()
    try #require(writer.status == .completed, "\(String(describing: writer.error))")
  }

  /// Read compressed samples so the test detects an accidental transcoding preset.
  private func encodedSamples(at url: URL, type: AVMediaType) async throws -> Data {
    let asset = AVURLAsset(url: url)
    let track = try #require(try await asset.loadTracks(withMediaType: type).first)
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    reader.add(output)
    #expect(reader.startReading())
    var data = Data()
    while let sample = output.copyNextSampleBuffer() {
      // Composition gaps may be represented by empty timing samples, not encoded media.
      if CMSampleBufferGetTotalSampleSize(sample) == 0 { continue }
      let block = try #require(CMSampleBufferGetDataBuffer(sample))
      let count = CMBlockBufferGetDataLength(block)
      var bytes = [UInt8](repeating: 0, count: count)
      #expect(CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count, destination: &bytes) == kCMBlockBufferNoErr)
      data.append(contentsOf: bytes)
    }
    #expect(reader.status == .completed)
    return data
  }

}
