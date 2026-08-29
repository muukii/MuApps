//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
@preconcurrency import VideoToolbox

/// Submits ordered VideoToolbox motion requests to one reusable session.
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

  private let session: __VTMotionEstimationSession
  private let textureAnalyzer = StabilizationFrameTextureAnalyzer()
  private var cachedTexture: (presentationTime: CMTime, energies: [Double])?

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
      var options: [CFString: Any] = [
        kVTMotionEstimationSessionCreationOption_MotionVectorSize:
          configuration.blockSize.rawValue,
        kVTMotionEstimationSessionCreationOption_UseMultiPassSearch:
          configuration.usesMultiPassSearch,
      ]
      if let label = configuration.label {
        options[kVTMotionEstimationSessionCreationOption_Label] = label
      }
      var createdSession: __VTMotionEstimationSession?
      let creationStatus = __VTMotionEstimationSessionCreate(
        nil,
        options as CFDictionary,
        UInt32(frameSize.width),
        UInt32(frameSize.height),
        &createdSession
      )
      guard creationStatus == noErr, let session = createdSession else {
        throw StabilizationError.cannotCreateMotionEstimationSession(
          creationStatus
        )
      }

      var sourceAttributes: CFDictionary?
      let attributesStatus = __VTMotionEstimationSessionCopySourcePixelBufferAttributes(
        session,
        &sourceAttributes
      )
      guard attributesStatus == noErr, let sourceAttributes else {
        __VTMotionEstimationSessionInvalidate(session)
        throw StabilizationError.cannotCreateMotionEstimationSession(
          attributesStatus
        )
      }

      self.frameSize = frameSize
      self.configuration = configuration
      self.session = session
      self.sourcePixelBufferAttributes = sourceAttributes as? [String: any Sendable] ?? [:]
    #endif
  }

  deinit {
    _ = __VTMotionEstimationSessionCompleteFrames(session)
    __VTMotionEstimationSessionInvalidate(session)
  }

  /// Creates the required first observation without submitting a frame pair.
  public func makeInitialObservation(
    at presentationTime: CMTime
  ) throws -> StabilizationMotionObservation {
    try StabilizationObservationEstimator()
      .makeInitialObservation(at: presentationTime)
  }

  /// Estimates reference-to-current global motion for one adjacent frame pair.
  ///
  /// This compatibility entry point submits immediately, then awaits the same
  /// request. Asset-wide callers use the internal submission handle to bound
  /// several requests without creating another VideoToolbox session.
  /// Set `currentFrameWillBeNextReference` only when the next request actually
  /// uses this request's current frame as its reference.
  public func analyze(
    referenceFrame: CVReadOnlyPixelBuffer,
    referenceTime: CMTime,
    currentFrame: CVReadOnlyPixelBuffer,
    presentationTime: CMTime,
    currentFrameWillBeNextReference: Bool = false
  ) async throws -> StabilizationMotionObservation {
    let request = try submit(
      referenceFrame: referenceFrame,
      referenceTime: referenceTime,
      currentFrame: currentFrame,
      presentationTime: presentationTime,
      currentFrameWillBeNextReference: currentFrameWillBeNextReference
    )
    let input = try await request.value()
    try Task.checkCancellation()
    return try input.makeObservation()
  }

  /// Submits one adjacent frame pair without waiting for earlier native work.
  ///
  /// Set `currentFrameWillBeNextReference` only when the next submitted request
  /// actually uses this request's current frame as its reference. A caller that
  /// enables the hint must await each request before submitting the next pair;
  /// cancellation of a queued pair would otherwise break that frame sequence.
  func submit(
    referenceFrame: CVReadOnlyPixelBuffer,
    referenceTime: CMTime,
    currentFrame: CVReadOnlyPixelBuffer,
    presentationTime: CMTime,
    currentFrameWillBeNextReference: Bool = false
  ) throws -> StabilizationFramePairRequest {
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

    let referenceEnergies: [Double]
    if let cachedTexture, cachedTexture.presentationTime == referenceTime {
      referenceEnergies = cachedTexture.energies
    } else {
      referenceEnergies = textureAnalyzer.blockTextureEnergies(
        frame: referenceFrame,
        sourceSize: frameSize,
        blockSize: configuration.blockSize.rawValue
      )
    }
    let currentEnergies = textureAnalyzer.blockTextureEnergies(
      frame: currentFrame,
      sourceSize: frameSize,
      blockSize: configuration.blockSize.rawValue
    )
    cachedTexture = (presentationTime, currentEnergies)
    let blockTextureWeights = textureAnalyzer.blockTextureWeights(
      referenceEnergies: referenceEnergies,
      currentEnergies: currentEnergies,
      minimumGradientEnergy: configuration.minimumTextureGradientEnergy
    )
    try Task.checkCancellation()
    guard blockTextureWeights.contains(where: { $0 > 0 }) else {
      return .completed(
        StabilizationFramePairInput(
          referenceTime: referenceTime,
          presentationTime: presentationTime,
          correspondences: []
        )
      )
    }

    let flags: VTMotionEstimationSession.FrameFlags =
      currentFrameWillBeNextReference
      ? [.currentBufferWillBeNextReferenceBuffer]
      : []
    let result = StabilizationAsyncResult<StabilizationFramePairInput>()
    let status = referenceFrame.withUnsafeBuffer { referencePixelBuffer in
      currentFrame.withUnsafeBuffer { currentPixelBuffer in
        __VTMotionEstimationSessionEstimateMotionVectors(
          session,
          referencePixelBuffer,
          currentPixelBuffer,
          __VTMotionEstimationFrameFlags(rawValue: flags.rawValue),
          nil
        ) { status, _, _, motionVectorPixelBuffer in
          guard status == noErr, let motionVectorPixelBuffer else {
            result.resume(
              throwing: StabilizationError.motionEstimationFailed(status)
            )
            return
          }
          do {
            // Copy the native output into Sendable value types before the
            // callback returns and the session can recycle its pixel buffer.
            let correspondences = try StabilizationMotionVectorDecoder.decode(
              motionVectorPixelBuffer,
              sourceSize: self.frameSize,
              blockSize: self.configuration.blockSize.rawValue,
              blockWeights: blockTextureWeights
            )
            result.resume(
              returning: StabilizationFramePairInput(
                referenceTime: referenceTime,
                presentationTime: presentationTime,
                correspondences: correspondences
              )
            )
          } catch {
            result.resume(throwing: error)
          }
        }
      }
    }
    guard status == noErr else {
      throw StabilizationError.motionEstimationFailed(status)
    }
    return StabilizationFramePairRequest { try await result.value() }
  }

  /// Waits until every request submitted to this session has completed.
  func completeFrames() throws {
    let status = __VTMotionEstimationSessionCompleteFrames(session)
    guard status == noErr else {
      throw StabilizationError.motionEstimationFailed(status)
    }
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

}

/// A bounded pipeline's handle to one already-submitted frame pair.
struct StabilizationFramePairRequest: Sendable {
  let value: @Sendable () async throws -> StabilizationFramePairInput

  static func completed(
    _ input: StabilizationFramePairInput
  ) -> Self {
    Self { input }
  }
}

/// Values copied from native output before deterministic CPU fitting begins.
struct StabilizationFramePairInput: Sendable {
  let referenceTime: CMTime
  let presentationTime: CMTime
  let correspondences: [StabilizationPointCorrespondence]

  func makeObservation() throws -> StabilizationMotionObservation {
    try StabilizationObservationEstimator().makeObservation(
      referenceTime: referenceTime,
      presentationTime: presentationTime,
      correspondences: correspondences
    )
  }
}

/// Bridges one native callback to exactly one structured-concurrency waiter.
private final class StabilizationAsyncResult<Value: Sendable>: @unchecked Sendable {
  private enum State {
    case pending
    case waiting(CheckedContinuation<Value, any Error>)
    case completed(Result<Value, any Error>)
  }

  private let lock = NSLock()
  private var state: State = .pending

  func value() async throws -> Value {
    try await withCheckedThrowingContinuation { continuation in
      let completedResult = lock.withLock { () -> Result<Value, any Error>? in
        switch state {
        case .pending:
          state = .waiting(continuation)
          return nil
        case .waiting:
          preconditionFailure("A native request may only have one waiter.")
        case .completed(let result):
          return result
        }
      }
      if let completedResult {
        continuation.resume(with: completedResult)
      }
    }
  }

  func resume(returning value: Value) {
    resume(with: .success(value))
  }

  func resume(throwing error: any Error) {
    resume(with: .failure(error))
  }

  private func resume(with result: Result<Value, any Error>) {
    let continuation = lock.withLock { () -> CheckedContinuation<Value, any Error>? in
      switch state {
      case .pending:
        state = .completed(result)
        return nil
      case .waiting(let continuation):
        state = .completed(result)
        return continuation
      case .completed:
        preconditionFailure("A native request completed more than once.")
      }
    }
    continuation?.resume(with: result)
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

  /// Measures one frame once so adjacent pairs can reuse the shared frame.
  func blockTextureEnergies(
    frame: CVReadOnlyPixelBuffer,
    sourceSize: CGSize,
    blockSize: Int
  ) -> [Double] {
    frame.withUnsafeBuffer { pixelBuffer in
      blockTextureEnergies(
        pixelBuffer: pixelBuffer,
        sourceSize: sourceSize,
        blockSize: blockSize
      )
    }
  }

  func blockTextureWeights(
    referenceEnergies: [Double],
    currentEnergies: [Double],
    minimumGradientEnergy: Double
  ) -> [Double] {
    guard referenceEnergies.count == currentEnergies.count else { return [] }
    guard minimumGradientEnergy > 0 else {
      return [Double](repeating: 1, count: referenceEnergies.count)
    }
    return zip(referenceEnergies, currentEnergies).map { reference, current in
      let energy = min(reference, current)
      guard energy >= minimumGradientEnergy else { return 0 }
      return min(energy / minimumGradientEnergy, 1)
    }
  }

  func blockTextureWeights(
    referencePixelBuffer: CVPixelBuffer,
    currentPixelBuffer: CVPixelBuffer,
    sourceSize: CGSize,
    blockSize: Int,
    minimumGradientEnergy: Double
  ) -> [Double] {
    let referenceEnergies = blockTextureEnergies(
      pixelBuffer: referencePixelBuffer,
      sourceSize: sourceSize,
      blockSize: blockSize
    )
    let currentEnergies = blockTextureEnergies(
      pixelBuffer: currentPixelBuffer,
      sourceSize: sourceSize,
      blockSize: blockSize
    )
    return blockTextureWeights(
      referenceEnergies: referenceEnergies,
      currentEnergies: currentEnergies,
      minimumGradientEnergy: minimumGradientEnergy
    )
  }

  private func blockTextureEnergies(
    pixelBuffer: CVPixelBuffer,
    sourceSize: CGSize,
    blockSize: Int
  ) -> [Double] {
    guard blockSize > 0 else { return [] }
    let validWidth = (Int(sourceSize.width) + blockSize - 1) / blockSize
    let validHeight = (Int(sourceSize.height) + blockSize - 1) / blockSize
    let samplesPerBlock = blockSize <= 4 ? 2 : 4
    return gradientEnergies(
      of: pixelBuffer,
      gridWidth: validWidth,
      gridHeight: validHeight,
      samplesPerBlock: samplesPerBlock
    )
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
