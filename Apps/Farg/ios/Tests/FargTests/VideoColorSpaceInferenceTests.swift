import AVFoundation
import CoreMedia
import CoreVideo
import Testing

@testable import Farg
@testable import FargMedia

/// Verifies conservative conversion from movie color tags to catalog identity.
@Suite("Video color-space inference")
struct VideoColorSpaceInferenceTests {

  @Test
  func appleLogIdentifiersResolveCompleteAppleColorSpaces() throws {
    let appleLog = try makeFormatDescription(
      logTransferFunction:
        kCMFormatDescriptionLogTransferFunction_AppleLog as String
    )
    let appleLog2 = try makeFormatDescription(
      logTransferFunction:
        kCVImageBufferLogTransferFunction_AppleLog2 as String
    )

    #expect(
      VideoColorSpaceInference.infer(from: [appleLog])
        == .Apple.appleLogBT2020
    )
    #expect(
      VideoColorSpaceInference.infer(from: [appleLog2])
        == .Apple.appleLog2WideGamut
    )
  }

  @Test
  func genericAndUnknownColorTagsRemainUnresolved() {
    let genericBT2020 = VideoMetadata.ColorMetadata(
      colorPrimaries: AVVideoColorPrimaries_ITU_R_2020,
      transferFunction: AVVideoTransferFunction_ITU_R_2100_HLG,
      logTransferFunction: nil,
      yCbCrMatrix: AVVideoYCbCrMatrix_ITU_R_2020
    )
    let unknownLog = VideoMetadata.ColorMetadata(
      colorPrimaries: nil,
      transferFunction: nil,
      logTransferFunction: "com.example.camera-log",
      yCbCrMatrix: nil
    )

    #expect(VideoColorSpaceInference.infer(from: genericBT2020) == nil)
    #expect(VideoColorSpaceInference.infer(from: unknownLog) == nil)
  }

  @Test
  func everyFormatDescriptionMustResolveToTheSameColorSpace() throws {
    let appleLog = try makeFormatDescription(
      logTransferFunction:
        kCMFormatDescriptionLogTransferFunction_AppleLog as String
    )
    let anotherAppleLog = try makeFormatDescription(
      logTransferFunction:
        kCMFormatDescriptionLogTransferFunction_AppleLog as String
    )
    let appleLog2 = try makeFormatDescription(
      logTransferFunction:
        kCVImageBufferLogTransferFunction_AppleLog2 as String
    )
    let untagged = try makeFormatDescription(logTransferFunction: nil)

    #expect(
      VideoColorSpaceInference.infer(from: [appleLog, anotherAppleLog])
        == .Apple.appleLogBT2020
    )
    #expect(
      VideoColorSpaceInference.infer(from: [appleLog, appleLog2]) == nil
    )
    #expect(
      VideoColorSpaceInference.infer(from: [appleLog, untagged]) == nil
    )
    #expect(
      VideoColorSpaceInference.infer(from: []) == nil
    )
  }

  @Test
  func assetWithoutVideoTrackThrowsInsteadOfReportingUnknown() async {
    await #expect(
      throws: VideoColorSpaceInferenceError.videoTrackUnavailable
    ) {
      try await VideoColorSpaceInference.infer(
        from: AVMutableComposition()
      )
    }
  }

  private func makeFormatDescription(
    logTransferFunction: String?
  ) throws -> CMFormatDescription {
    let extensions: CFDictionary? = logTransferFunction.map {
      [
        kCMFormatDescriptionExtension_LogTransferFunction as String: $0
      ] as CFDictionary
    }
    var formatDescription: CMFormatDescription?
    let status = CMVideoFormatDescriptionCreate(
      allocator: kCFAllocatorDefault,
      codecType: kCMVideoCodecType_HEVC,
      width: 1_920,
      height: 1_080,
      extensions: extensions,
      formatDescriptionOut: &formatDescription
    )

    #expect(status == noErr)
    return try #require(formatDescription)
  }
}
