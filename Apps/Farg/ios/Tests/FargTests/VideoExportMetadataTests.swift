import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import Testing

@testable import Farg
@testable import FargMedia

/// Verifies metadata retained by Färg's flattened QuickTime exports.
@Suite("Video export metadata")
struct VideoExportMetadataTests {

  private static let hfrFrameDuration = CMTime(value: 1, timescale: 120)
  private static let hfrFrameCount = 24

  @Test
  func replacesSlowMotionIntentAndPreservesDescriptiveMetadata() async throws {
    let title = metadataItem(
      identifier: .quickTimeMetadataTitle,
      value: "HFR source" as NSString
    )
    let slowMotionIntent = metadataItem(
      identifier: .quickTimeMetadataFullFrameRatePlaybackIntent,
      value: NSNumber(value: UInt8(0)),
      dataType: kCMMetadataBaseDataType_UInt8 as String
    )

    let output = try await VideoExportMetadata.movieItems(
      from: [title, slowMotionIntent]
    )

    #expect(output.count == 2)
    #expect(try await VideoExportMetadata.hasFullFrameRatePlaybackIntent(in: output))
    let outputTitle = try #require(
      output.first { $0.identifier == .quickTimeMetadataTitle }
    )
    #expect(try await outputTitle.load(.stringValue) == "HFR source")
    #expect(outputTitle !== title)
  }

  @Test
  func removesMetadataThatWouldMisdescribeFlattenedMedia() async throws {
    let cameraMake = metadataItem(
      identifier: .quickTimeMetadataMake,
      value: "Camera maker" as NSString
    )
    let sourceOrientation = metadataItem(
      identifier: .quickTimeMetadataVideoOrientation,
      value: NSNumber(value: 90)
    )
    let livePhotoIdentifier = metadataItem(
      identifier: .quickTimeMetadataContentIdentifier,
      value: "paired-photo-identifier" as NSString
    )

    let output = try await VideoExportMetadata.trackItems(
      from: [cameraMake, sourceOrientation, livePhotoIdentifier]
    )

    #expect(output.map(\.identifier) == [.quickTimeMetadataMake])
  }

  @Test
  func writerRoundTripRetainsHFRSampleTimingAndSerializedMetadata() async throws {
    let sourceURL = temporaryMovieURL()
    let outputURL = temporaryMovieURL()
    defer {
      try? FileManager.default.removeItem(at: sourceURL)
      try? FileManager.default.removeItem(at: outputURL)
    }

    try await makeHFRFixture(at: sourceURL)
    let sourceAsset = AVURLAsset(url: sourceURL)
    let sourceTrack = try #require(
      try await sourceAsset.loadTracks(withMediaType: .video).first
    )
    let sourceTimeRange = try await sourceTrack.load(.timeRange)
    let sourcePresentationTimes = try samplePresentationTimes(
      asset: sourceAsset,
      track: sourceTrack
    )
    let exportMetadata = try await VideoExportMetadata.load(
      from: sourceAsset,
      primaryVideoTrack: sourceTrack
    )
    try await makeHFRFixture(
      at: outputURL,
      applying: exportMetadata
    )

    let outputAsset = AVURLAsset(url: outputURL)
    let outputTrack = try #require(
      try await outputAsset.loadTracks(withMediaType: .video).first
    )
    let outputTimeRange = try await outputTrack.load(.timeRange)
    let outputFrameRate = try await outputTrack.load(.nominalFrameRate)
    let presentationTimes = try samplePresentationTimes(
      asset: outputAsset,
      track: outputTrack
    )

    #expect(
      abs(outputTimeRange.duration.seconds - sourceTimeRange.duration.seconds)
        <= Self.hfrFrameDuration.seconds
    )
    #expect(abs(Double(outputFrameRate) - 120) < 0.01)
    #expect(sourcePresentationTimes.count == Self.hfrFrameCount)
    #expect(
      presentationTimes.count == sourcePresentationTimes.count,
      "source PTS: \(sourcePresentationTimes); output PTS: \(presentationTimes)"
    )
    for (sourceTime, outputTime) in zip(
      sourcePresentationTimes,
      presentationTimes
    ) {
      #expect(
        abs(outputTime.seconds - sourceTime.seconds) < 0.000_001,
        "source PTS: \(sourceTime); output PTS: \(outputTime)"
      )
    }

    let movieItems = try await outputAsset.load(.metadata)
    #expect(
      try await VideoExportMetadata.hasFullFrameRatePlaybackIntent(
        in: movieItems
      )
    )
    let title = try #require(
      movieItems.first { $0.identifier == .quickTimeMetadataTitle }
    )
    #expect(try await title.load(.stringValue) == "HFR integration source")

    let trackItems = try await outputTrack.load(.metadata)
    let lensModel = try #require(
      trackItems.first {
        $0.identifier == .quickTimeMetadataCameraLensModel
      }
    )
    #expect(try await lensModel.load(.stringValue) == "Fixture 120 fps camera")
  }

  private func makeHFRFixture(
    at outputURL: URL,
    applying exportMetadata: VideoExportMetadata? = nil
  ) async throws {
    let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
    if exportMetadata == nil {
      writer.metadata = [
        metadataItem(
          identifier: .quickTimeMetadataTitle,
          value: "HFR integration source" as NSString,
          dataType: kCMMetadataBaseDataType_UTF8 as String
        ),
        metadataItem(
          identifier: .quickTimeMetadataFullFrameRatePlaybackIntent,
          value: NSNumber(value: UInt8(0)),
          dataType: kCMMetadataBaseDataType_UInt8 as String
        ),
      ]
    }

    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: 64,
        AVVideoHeightKey: 64,
        AVVideoColorPropertiesKey: VideoColorInfo.sdrRec709.avVideoColorProperties,
        AVVideoCompressionPropertiesKey: [
          AVVideoAverageBitRateKey: 500_000,
          AVVideoExpectedSourceFrameRateKey: 120,
          AVVideoMaxKeyFrameIntervalKey: 120,
        ],
      ]
    )
    if let exportMetadata {
      exportMetadata.apply(
        to: writer,
        primaryVideoInput: input
      )
    } else {
      input.metadata = [
        metadataItem(
          identifier: .quickTimeMetadataCameraLensModel,
          value: "Fixture 120 fps camera" as NSString,
          dataType: kCMMetadataBaseDataType_UTF8 as String
        )
      ]
    }
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String:
          Int(kCVPixelFormatType_32BGRA),
        kCVPixelBufferWidthKey as String: 64,
        kCVPixelBufferHeightKey as String: 64,
        kCVPixelBufferIOSurfacePropertiesKey as String:
          [:] as [String: String],
      ]
    )
    guard writer.canAdd(input) else {
      throw MetadataFixtureError.cannotAddVideoInput
    }
    writer.add(input)
    try writer.start()
    writer.startSession(atSourceTime: .zero)

    for frameIndex in 0..<Self.hfrFrameCount {
      while input.isReadyForMoreMediaData == false {
        try await Task.sleep(for: .milliseconds(1))
      }
      let presentationTime = CMTimeMultiply(
        Self.hfrFrameDuration,
        multiplier: Int32(frameIndex)
      )
      guard
        adaptor.append(
          try makePixelBuffer(frameIndex: frameIndex),
          withPresentationTime: presentationTime
        )
      else {
        throw writer.error ?? MetadataFixtureError.cannotAppendFrame
      }
    }

    input.markAsFinished()
    await writer.finishWriting()
    guard writer.status == .completed else {
      throw writer.error ?? MetadataFixtureError.cannotFinishWriting
    }
  }

  private func makePixelBuffer(frameIndex: Int) throws -> CVPixelBuffer {
    var pixelBuffer: CVPixelBuffer?
    let status = CVPixelBufferCreate(
      kCFAllocatorDefault,
      64,
      64,
      kCVPixelFormatType_32BGRA,
      [
        kCVPixelBufferIOSurfacePropertiesKey as String:
          [:] as [String: String]
      ] as CFDictionary,
      &pixelBuffer
    )
    guard status == kCVReturnSuccess, let pixelBuffer else {
      throw MetadataFixtureError.cannotCreatePixelBuffer(status)
    }

    CVPixelBufferLockBaseAddress(pixelBuffer, [])
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
    guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
      throw MetadataFixtureError.missingPixelBufferStorage
    }
    memset(
      baseAddress,
      Int32((frameIndex * 7) % 255),
      CVPixelBufferGetDataSize(pixelBuffer)
    )
    return pixelBuffer
  }

  private func samplePresentationTimes(
    asset: AVAsset,
    track: AVAssetTrack
  ) throws -> [CMTime] {
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String:
          Int(kCVPixelFormatType_32BGRA)
      ]
    )
    guard reader.canAdd(output) else {
      throw MetadataFixtureError.cannotAddReaderOutput
    }
    reader.add(output)
    try reader.start()

    var presentationTimes: [CMTime] = []
    while let sampleBuffer = output.copyNextSampleBuffer() {
      presentationTimes.append(sampleBuffer.presentationTimeStamp)
    }
    guard reader.status == .completed else {
      throw reader.error ?? MetadataFixtureError.cannotReadOutput
    }
    return presentationTimes
  }

  private func temporaryMovieURL() -> URL {
    FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString)
      .appendingPathExtension("mov")
  }

  private func metadataItem(
    identifier: AVMetadataIdentifier,
    value: any NSCopying & NSObjectProtocol,
    dataType: String? = nil
  ) -> AVMutableMetadataItem {
    let item = AVMutableMetadataItem()
    item.identifier = identifier
    item.value = value
    item.dataType = dataType
    return item
  }
}

/// Failures that indicate a synthetic HFR fixture could not be produced.
private enum MetadataFixtureError: Error {
  case cannotAddVideoInput
  case cannotAppendFrame
  case cannotFinishWriting
  case cannotCreatePixelBuffer(CVReturn)
  case missingPixelBufferStorage
  case cannotAddReaderOutput
  case cannotReadOutput
}
