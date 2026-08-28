//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

/// Serializes VideoToolbox motion estimation and converts it to global motion.
///
/// The analyzer expects display-oriented pixel buffers whose dimensions match
/// `frameSize`. Callers retain ownership of decoding, preferred-transform
/// application, and presentation-time enumeration. Returned observations are
/// value types and do not retain the hardware session or pixel buffers.
public actor StabilizationMotionAnalyzer {

  /// Dimensions required for every submitted display-oriented frame.
  public nonisolated let frameSize: CGSize

  /// Hardware policy captured when the underlying session was created.
  public nonisolated let configuration: StabilizationMotionAnalyzerConfiguration

  /// Native source attributes a decoder or pixel-transfer stage may target.
  public nonisolated let sourcePixelBufferAttributes: [String: any Sendable]

  private let session: VTMotionEstimationSession
  private let sessionGate = StabilizationSessionGate()
  private let textureAnalyzer = StabilizationFrameTextureAnalyzer()
  private var observationEstimator = StabilizationObservationEstimator()

  /// Creates one fixed-geometry VideoToolbox motion-estimation session.
  public init(
    frameSize: CGSize,
    configuration: StabilizationMotionAnalyzerConfiguration = .standard
  ) throws {
    guard
      frameSize.width.isFinite,
      frameSize.height.isFinite,
      frameSize.width > 0,
      frameSize.height > 0,
      frameSize.width.rounded() == frameSize.width,
      frameSize.height.rounded() == frameSize.height,
      frameSize.width <= Double(UInt32.max),
      frameSize.height <= Double(UInt32.max)
    else {
      throw StabilizationError.invalidSourceSize(frameSize)
    }

    #if targetEnvironment(simulator)
      // The iOS 26 Simulator implementation traps inside session creation, so
      // this must be rejected before entering VideoToolbox rather than caught.
      throw StabilizationError.unsupportedMotionEstimationEnvironment
    #else
      let blockSize: VTMotionEstimationSession.BlockSize = {
        switch configuration.blockSize {
        case .fourByFour:
          return .blockSize4x4
        case .sixteenBySixteen:
          return .blockSize16x16
        }
      }()
      let session: VTMotionEstimationSession
      do {
        session = try VTMotionEstimationSession(
          width: UInt32(frameSize.width),
          height: UInt32(frameSize.height),
          motionVectorSize: blockSize,
          useMultiPassSearch: configuration.usesMultiPassSearch,
          label: configuration.label
        )
      } catch {
        throw StabilizationError.cannotCreateMotionEstimationSession(
          Self.statusCode(from: error)
        )
      }

      self.frameSize = frameSize
      self.configuration = configuration
      self.session = session
      self.sourcePixelBufferAttributes = session.sourcePixelBufferAttributes
    #endif
  }

  /// Creates the required first observation without submitting a frame pair.
  public func makeInitialObservation(
    at presentationTime: CMTime
  ) throws -> StabilizationMotionObservation {
    try observationEstimator.makeInitialObservation(at: presentationTime)
  }

  /// Estimates reference-to-current global motion for one adjacent frame pair.
  ///
  /// Set `currentFrameWillBeNextReference` only when the next submitted request
  /// actually uses this request's current frame as its reference. A caller that
  /// enables the hint must await each request before submitting the next pair;
  /// cancellation of a queued pair would otherwise break that frame sequence.
  public func analyze(
    referenceFrame: CVReadOnlyPixelBuffer,
    referenceTime: CMTime,
    currentFrame: CVReadOnlyPixelBuffer,
    presentationTime: CMTime,
    currentFrameWillBeNextReference: Bool = false
  ) async throws -> StabilizationMotionObservation {
    try Task.checkCancellation()
    guard referenceTime.isNumeric else {
      throw StabilizationError.invalidPresentationTime(referenceTime)
    }
    guard presentationTime.isNumeric else {
      throw StabilizationError.invalidPresentationTime(presentationTime)
    }
    let referencePixelFormat = try Self.validate(
      frame: referenceFrame,
      expectedSize: frameSize
    )
    let currentPixelFormat = try Self.validate(
      frame: currentFrame,
      expectedSize: frameSize
    )
    guard referencePixelFormat == currentPixelFormat else {
      throw StabilizationError.motionEstimationFramePixelFormatsDiffer(
        reference: referencePixelFormat,
        current: currentPixelFormat
      )
    }

    let blockTextureWeights = textureAnalyzer.blockTextureWeights(
      referenceFrame: referenceFrame,
      currentFrame: currentFrame,
      sourceSize: frameSize,
      blockSize: configuration.blockSize.rawValue,
      minimumGradientEnergy: configuration.minimumTextureGradientEnergy
    )
    try Task.checkCancellation()
    guard blockTextureWeights.contains(where: { $0 > 0 }) else {
      return try observationEstimator.makeObservation(
        referenceTime: referenceTime,
        presentationTime: presentationTime,
        correspondences: []
      )
    }

    let flags: VTMotionEstimationSession.FrameFlags =
      currentFrameWillBeNextReference
      ? [.currentBufferWillBeNextReferenceBuffer]
      : []
    let session = session
    let correspondences = try await sessionGate.withExclusiveAccess {
      let request = Task.detached(priority: Task.currentPriority) {
        try await session.motion(
          of: currentFrame,
          comparedTo: referenceFrame,
          flags: flags
        )
      }
      let motion: VTMotionEstimationSession.Motion
      do {
        // VideoToolbox has no cancellation contract for a suspended motion
        // call. Let native work finish so the warmed session remains reusable.
        motion = try await request.value
      } catch {
        throw StabilizationError.motionEstimationFailed(
          Self.statusCode(from: error)
        )
      }
      try Task.checkCancellation()
      // Consume the returned buffer before another request may let the native
      // session recycle output storage.
      return try StabilizationMotionVectorDecoder.decode(
        motion.motionVector,
        sourceSize: frameSize,
        blockSize: configuration.blockSize.rawValue,
        blockWeights: blockTextureWeights
      )
    }
    return try observationEstimator.makeObservation(
      referenceTime: referenceTime,
      presentationTime: presentationTime,
      correspondences: correspondences
    )
  }

  private nonisolated static func validate(
    frame: CVReadOnlyPixelBuffer,
    expectedSize: CGSize
  ) throws -> OSType {
    let properties = frame.withUnsafeBuffer { pixelBuffer in
      (
        size: CGSize(
          width: CVPixelBufferGetWidth(pixelBuffer),
          height: CVPixelBufferGetHeight(pixelBuffer)
        ),
        pixelFormat: CVPixelBufferGetPixelFormatType(pixelBuffer)
      )
    }
    guard properties.size == expectedSize else {
      throw StabilizationError.invalidMotionEstimationFrameSize(
        expected: expectedSize,
        actual: properties.size
      )
    }
    return properties.pixelFormat
  }

  private nonisolated static func statusCode(from error: any Error) -> OSStatus {
    OSStatus(clamping: (error as NSError).code)
  }

}

/// Decodes VideoToolbox's padded, current-to-reference vector field.
enum StabilizationMotionVectorDecoder {

  static func decode(
    _ motionVectors: CVReadOnlyPixelBuffer,
    sourceSize: CGSize,
    blockSize: Int,
    blockWeights: [Double]? = nil
  ) throws -> [StabilizationPointCorrespondence] {
    try motionVectors.withUnsafeBuffer { pixelBuffer in
      try decode(
        pixelBuffer,
        sourceSize: sourceSize,
        blockSize: blockSize,
        blockWeights: blockWeights
      )
    }
  }

  static func decode(
    _ pixelBuffer: CVPixelBuffer,
    sourceSize: CGSize,
    blockSize: Int,
    blockWeights: [Double]? = nil
  ) throws -> [StabilizationPointCorrespondence] {
    guard
      blockSize > 0,
      sourceSize.width.isFinite,
      sourceSize.height.isFinite,
      sourceSize.width > 0,
      sourceSize.height > 0,
      sourceSize.width.rounded() == sourceSize.width,
      sourceSize.height.rounded() == sourceSize.height,
      sourceSize.width <= Double(Int.max),
      sourceSize.height <= Double(Int.max)
    else {
      throw StabilizationError.invalidMotionVectorBuffer
    }
    guard CVPixelBufferIsPlanar(pixelBuffer) == false else {
      throw StabilizationError.invalidMotionVectorBuffer
    }
    let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
    guard format == kCVPixelFormatType_TwoComponent16Half else {
      throw StabilizationError.unsupportedMotionVectorPixelFormat(format)
    }
    let bytesPerVector = MemoryLayout<Float16>.stride * 2

    let sourcePixelWidth = Int(sourceSize.width)
    let sourcePixelHeight = Int(sourceSize.height)
    let validWidth = (sourcePixelWidth + blockSize - 1) / blockSize
    let validHeight = (sourcePixelHeight + blockSize - 1) / blockSize
    let storageWidth = CVPixelBufferGetWidth(pixelBuffer)
    let storageHeight = CVPixelBufferGetHeight(pixelBuffer)
    let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
    guard
      validWidth > 0,
      validHeight > 0,
      storageWidth >= validWidth,
      storageHeight >= validHeight,
      bytesPerRow >= storageWidth * bytesPerVector
    else {
      throw StabilizationError.invalidMotionVectorBuffer
    }
    if let blockWeights, blockWeights.count != validWidth * validHeight {
      throw StabilizationError.invalidMotionVectorBuffer
    }

    let lockStatus = CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
    guard lockStatus == kCVReturnSuccess else {
      throw StabilizationError.invalidMotionVectorBuffer
    }
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
    guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else {
      throw StabilizationError.invalidMotionVectorBuffer
    }

    let sourceWidth = Double(sourceSize.width)
    let sourceHeight = Double(sourceSize.height)
    let longerDimension = max(sourceWidth, sourceHeight)
    var correspondences: [StabilizationPointCorrespondence] = []
    correspondences.reserveCapacity(validWidth * validHeight)

    for row in 0..<validHeight {
      let rowAddress = baseAddress.advanced(by: row * bytesPerRow)
      for column in 0..<validWidth {
        let vectorAddress = rowAddress.advanced(
          by: column * bytesPerVector
        )
        let values = vectorAddress.assumingMemoryBound(to: Float16.self)
        let vector = (x: Double(values[0]), y: Double(values[1]))
        guard vector.x.isFinite, vector.y.isFinite else { continue }
        let weight = blockWeights?[row * validWidth + column] ?? 1
        guard weight.isFinite, weight > 0 else { continue }

        let blockMinX = Double(column * blockSize)
        let blockMaxX = min(blockMinX + Double(blockSize), sourceWidth)
        let blockMinY = Double(row * blockSize)
        let blockMaxY = min(blockMinY + Double(blockSize), sourceHeight)
        let currentPixelX = (blockMinX + blockMaxX) / 2
        let currentPixelY = (blockMinY + blockMaxY) / 2
        let referencePixelX = currentPixelX + vector.x
        let referencePixelY = currentPixelY + vector.y
        let referencePoint = CGPoint(
          x: (referencePixelX - sourceWidth / 2) / longerDimension,
          y: (sourceHeight / 2 - referencePixelY) / longerDimension
        )
        let currentPoint = CGPoint(
          x: (currentPixelX - sourceWidth / 2) / longerDimension,
          y: (sourceHeight / 2 - currentPixelY) / longerDimension
        )
        correspondences.append(
          StabilizationPointCorrespondence(
            referencePoint: referencePoint,
            currentPoint: currentPoint,
            weight: weight
          )
        )
      }
    }
    return correspondences
  }
}

/// Produces block-local confidence because VideoToolbox exposes no such map.
struct StabilizationFrameTextureAnalyzer {

  private let context = CIContext(options: [
    .cacheIntermediates: false
  ])
  private let colorSpace = CGColorSpaceCreateDeviceRGB()

  func blockTextureWeights(
    referenceFrame: CVReadOnlyPixelBuffer,
    currentFrame: CVReadOnlyPixelBuffer,
    sourceSize: CGSize,
    blockSize: Int,
    minimumGradientEnergy: Double
  ) -> [Double] {
    referenceFrame.withUnsafeBuffer { referencePixelBuffer in
      currentFrame.withUnsafeBuffer { currentPixelBuffer in
        blockTextureWeights(
          referencePixelBuffer: referencePixelBuffer,
          currentPixelBuffer: currentPixelBuffer,
          sourceSize: sourceSize,
          blockSize: blockSize,
          minimumGradientEnergy: minimumGradientEnergy
        )
      }
    }
  }

  func blockTextureWeights(
    referencePixelBuffer: CVPixelBuffer,
    currentPixelBuffer: CVPixelBuffer,
    sourceSize: CGSize,
    blockSize: Int,
    minimumGradientEnergy: Double
  ) -> [Double] {
    guard blockSize > 0 else { return [] }
    let validWidth = (Int(sourceSize.width) + blockSize - 1) / blockSize
    let validHeight = (Int(sourceSize.height) + blockSize - 1) / blockSize
    guard minimumGradientEnergy > 0 else {
      return [Double](repeating: 1, count: validWidth * validHeight)
    }

    let samplesPerBlock = blockSize <= 4 ? 2 : 4
    let referenceEnergies = gradientEnergies(
      of: referencePixelBuffer,
      gridWidth: validWidth,
      gridHeight: validHeight,
      samplesPerBlock: samplesPerBlock
    )
    let currentEnergies = gradientEnergies(
      of: currentPixelBuffer,
      gridWidth: validWidth,
      gridHeight: validHeight,
      samplesPerBlock: samplesPerBlock
    )
    return zip(referenceEnergies, currentEnergies).map { reference, current in
      let energy = min(reference, current)
      guard energy >= minimumGradientEnergy else { return 0 }
      return min(energy / minimumGradientEnergy, 1)
    }
  }

  private func gradientEnergies(
    of pixelBuffer: CVPixelBuffer,
    gridWidth: Int,
    gridHeight: Int,
    samplesPerBlock: Int
  ) -> [Double] {
    let sourceWidth = CVPixelBufferGetWidth(pixelBuffer)
    let sourceHeight = CVPixelBufferGetHeight(pixelBuffer)
    let width = gridWidth * samplesPerBlock
    let height = gridHeight * samplesPerBlock
    let image = CIImage(cvPixelBuffer: pixelBuffer).transformed(
      by: CGAffineTransform(
        scaleX: Double(width) / Double(sourceWidth),
        y: Double(height) / Double(sourceHeight)
      )
    )
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    pixels.withUnsafeMutableBytes { bytes in
      context.render(
        image,
        toBitmap: bytes.baseAddress!,
        rowBytes: width * 4,
        bounds: CGRect(x: 0, y: 0, width: width, height: height),
        format: .RGBA8,
        colorSpace: colorSpace
      )
    }

    return (0..<(gridWidth * gridHeight)).map { blockIndex in
      let blockColumn = blockIndex % gridWidth
      let blockRow = blockIndex / gridWidth
      let firstColumn = blockColumn * samplesPerBlock
      let firstRow = blockRow * samplesPerBlock
      var differenceSum = 0.0
      var comparisonCount = 0

      for localRow in 0..<samplesPerBlock {
        for localColumn in 0..<samplesPerBlock {
          let column = firstColumn + localColumn
          let row = firstRow + localRow
          let index = (row * width + column) * 4
          let luma = Self.luma(at: index, pixels: pixels)
          if localColumn > 0 {
            differenceSum += abs(
              luma - Self.luma(at: index - 4, pixels: pixels)
            )
            comparisonCount += 1
          }
          if localRow > 0 {
            differenceSum += abs(
              luma - Self.luma(at: index - width * 4, pixels: pixels)
            )
            comparisonCount += 1
          }
        }
      }
      guard comparisonCount > 0 else { return 0 }
      return differenceSum / Double(comparisonCount)
    }
  }

  private static func luma(at index: Int, pixels: [UInt8]) -> Double {
    let red = Double(pixels[index]) / 255
    let green = Double(pixels[index + 1]) / 255
    let blue = Double(pixels[index + 2]) / 255
    return red * 0.2126 + green * 0.7152 + blue * 0.0722
  }
}
