import CoreGraphics
import CoreImage
import CoreVideo
import Testing

@testable import FargMotionBlur

/// Protects the source-side half of Färg's LUT color contract.
///
/// A video composition's Rec.709 properties also describe its requested source
/// color space. These capabilities ensure AVFoundation may deliver native
/// Apple Log/10-bit YCbCr frames for conversion inside the compositor instead
/// of converting them to Rec.709 before the LUT.
@Suite("Motion Blur color negotiation")
struct MotionBlurColorNegotiationTests {

  @Test
  func compositorPreservesWideAndHDRSourceColor() throws {
    let compositor = MotionBlurVideoCompositor()

    #expect(compositor.supportsWideColorSourceFrames)
    #expect(compositor.supportsHDRSourceFrames)
    #expect(compositor.canConformColorOfSourceFrames)

    let attributes = try #require(
      compositor.sourcePixelBufferAttributes
    )
    let formats = try #require(
      attributes[kCVPixelBufferPixelFormatTypeKey as String] as? [Int]
    )
    #expect(
      formats.contains(
        Int(kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange)
      )
    )
    #expect(
      formats.contains(
        Int(kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
      )
    )
    #expect(formats.contains(Int(kCVPixelFormatType_64RGBAHalf)))
  }

  @Test
  func unmanagedSourcePolicyPreservesEncodedLogChannelValues() throws {
    var optionalPixelBuffer: CVPixelBuffer?
    let creationStatus = CVPixelBufferCreate(
      kCFAllocatorDefault,
      1,
      1,
      kCVPixelFormatType_32BGRA,
      nil,
      &optionalPixelBuffer
    )
    #expect(creationStatus == kCVReturnSuccess)
    let pixelBuffer = try #require(optionalPixelBuffer)

    do {
      let lockStatus = CVPixelBufferLockBaseAddress(pixelBuffer, [])
      try #require(lockStatus == kCVReturnSuccess)
      defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
      let baseAddress = try #require(CVPixelBufferGetBaseAddress(pixelBuffer))
      let bytes = baseAddress.assumingMemoryBound(to: UInt8.self)
      bytes[0] = 128
      bytes[1] = 128
      bytes[2] = 128
      bytes[3] = 255
    }

    CVBufferSetAttachment(
      pixelBuffer,
      kCVImageBufferColorPrimariesKey,
      kCVImageBufferColorPrimaries_ITU_R_2020,
      .shouldPropagate
    )
    CVBufferSetAttachment(
      pixelBuffer,
      kCVImageBufferTransferFunctionKey,
      kCVImageBufferTransferFunction_ITU_R_709_2,
      .shouldPropagate
    )
    CVBufferSetAttachment(
      pixelBuffer,
      kCVImageBufferYCbCrMatrixKey,
      kCVImageBufferYCbCrMatrix_ITU_R_2020,
      .shouldPropagate
    )
    CVBufferSetAttachment(
      pixelBuffer,
      kCVImageBufferLogTransferFunctionKey,
      kCVImageBufferLogTransferFunction_AppleLog,
      .shouldPropagate
    )

    let workingColorSpace = try #require(
      CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
    )
    let context = CIContext(options: [
      .workingFormat: CIFormat.RGBAh,
      .workingColorSpace: workingColorSpace,
    ])
    let automaticImage = MotionBlurSourceColorManagement.automatic
      .makeSourceImage(from: pixelBuffer)
    let unmanagedImage = MotionBlurSourceColorManagement.unmanaged
      .makeSourceImage(from: pixelBuffer)

    func sample(_ image: CIImage) -> [Float] {
      var components = [Float](repeating: 0, count: 4)
      components.withUnsafeMutableBytes { bytes in
        context.render(
          image,
          toBitmap: bytes.baseAddress!,
          rowBytes: MemoryLayout<Float>.stride * 4,
          bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
          format: .RGBAf,
          colorSpace: workingColorSpace
        )
      }
      return components
    }

    let automaticComponents = sample(automaticImage)
    let unmanagedComponents = sample(unmanagedImage)
    let encodedMidpoint = Float(128) / Float(255)

    #expect(unmanagedImage.colorSpace == nil)
    for component in unmanagedComponents.prefix(3) {
      #expect(abs(component - encodedMidpoint) < 0.001)
    }
    // Automatic Core Image decoding interprets Apple Log, while unmanaged
    // input deliberately leaves that interpretation to Farg's post-processor.
    #expect(abs(automaticComponents[0] - unmanagedComponents[0]) > 0.1)
  }
}
