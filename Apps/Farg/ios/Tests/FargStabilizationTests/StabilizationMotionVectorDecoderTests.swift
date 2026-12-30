//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreVideo
import Testing

@testable import FargStabilization

@Suite("VideoToolbox motion-vector decoding")
struct StabilizationMotionVectorDecoderTests {

  @Test
  func decoderUsesValidGridAndConvertsCurrentToReferenceVectors() throws {
    let pixelBuffer = try makeMotionVectorBuffer(
      storageWidth: 8,
      storageHeight: 8,
      validWidth: 5,
      validHeight: 5,
      validVector: (-4, -2),
      paddingVector: (120, 120)
    )

    let correspondences = try StabilizationMotionVectorDecoder.decode(
      pixelBuffer,
      sourceSize: CGSize(width: 20, height: 17),
      blockSize: 4
    )
    let fit = try StabilizationGlobalMotionEstimator().estimate(
      correspondences: correspondences
    )

    #expect(correspondences.count == 25)
    expectClose(fit.transform.translation.x, 0.2)
    expectClose(fit.transform.translation.y, -0.1)
    expectClose(fit.transform.rotationRadians, 0)
    expectClose(fit.transform.scale, 1)
  }

  @Test
  func decoderSkipsNonfiniteVectorsWithoutReadingPaddingCells() throws {
    let pixelBuffer = try makeMotionVectorBuffer(
      storageWidth: 8,
      storageHeight: 8,
      validWidth: 5,
      validHeight: 5,
      validVector: (-4, -2),
      paddingVector: (.nan, .nan),
      nonfiniteValidCell: (column: 2, row: 3)
    )

    let correspondences = try StabilizationMotionVectorDecoder.decode(
      pixelBuffer,
      sourceSize: CGSize(width: 20, height: 17),
      blockSize: 4
    )

    #expect(correspondences.count == 24)
  }

  @Test
  func decoderExcludesFlatMajorityUsingBlockTextureWeights() throws {
    let validWidth = 10
    let validHeight = 10
    let pixelBuffer = try makeMotionVectorBuffer(
      storageWidth: validWidth,
      storageHeight: validHeight,
      validWidth: validWidth,
      validHeight: validHeight,
      validVector: (0, 0),
      paddingVector: (0, 0)
    )
    let trackedCells = (0..<validHeight).flatMap { row in
      [(column: 1, row: row), (column: 8, row: row)]
    }
    try overwriteMotionVectors(
      in: pixelBuffer,
      cells: trackedCells,
      vector: (-4, -2)
    )
    var blockWeights = [Double](
      repeating: 0,
      count: validWidth * validHeight
    )
    for cell in trackedCells {
      blockWeights[cell.row * validWidth + cell.column] = 1
    }

    let correspondences = try StabilizationMotionVectorDecoder.decode(
      pixelBuffer,
      sourceSize: CGSize(width: 40, height: 40),
      blockSize: 4,
      blockWeights: blockWeights
    )
    let fit = try StabilizationGlobalMotionEstimator().estimate(
      correspondences: correspondences
    )

    #expect(correspondences.count == trackedCells.count)
    expectClose(fit.transform.translation.x, 0.1)
    expectClose(fit.transform.translation.y, -0.05)
  }

  @Test
  func textureAnalyzerRejectsAFlatBlockAndKeepsLocalDetail() throws {
    let frame = try makeHalfFlatHalfTexturedFrame(width: 64, height: 32)

    let weights = StabilizationFrameTextureAnalyzer().blockTextureWeights(
      referencePixelBuffer: frame,
      currentPixelBuffer: frame,
      sourceSize: CGSize(width: 64, height: 32),
      blockSize: 32,
      minimumGradientEnergy: 0.05
    )

    #expect(weights == [0, 1])
  }

  @Test
  func decoderRejectsInvalidBlockGeometryAndWeightCount() throws {
    let pixelBuffer = try makeMotionVectorBuffer(
      storageWidth: 5,
      storageHeight: 5,
      validWidth: 5,
      validHeight: 5,
      validVector: (0, 0),
      paddingVector: (0, 0)
    )

    #expect(throws: StabilizationError.invalidMotionVectorBuffer) {
      try StabilizationMotionVectorDecoder.decode(
        pixelBuffer,
        sourceSize: CGSize(width: 20, height: 20),
        blockSize: 0
      )
    }
    #expect(throws: StabilizationError.invalidMotionVectorBuffer) {
      try StabilizationMotionVectorDecoder.decode(
        pixelBuffer,
        sourceSize: CGSize(width: 20, height: 20),
        blockSize: 4,
        blockWeights: [1]
      )
    }
  }

  @Test
  func decoderRejectsStorageSmallerThanTheValidGrid() throws {
    let pixelBuffer = try makeMotionVectorBuffer(
      storageWidth: 4,
      storageHeight: 4,
      validWidth: 4,
      validHeight: 4,
      validVector: (0, 0),
      paddingVector: (0, 0)
    )

    #expect(throws: StabilizationError.invalidMotionVectorBuffer) {
      try StabilizationMotionVectorDecoder.decode(
        pixelBuffer,
        sourceSize: CGSize(width: 20, height: 20),
        blockSize: 4
      )
    }
  }

  @Test
  func decoderRejectsAnUndocumentedPixelFormat() throws {
    let pixelBuffer = try makePixelBuffer(
      width: 8,
      height: 8,
      pixelFormat: kCVPixelFormatType_32BGRA
    )

    #expect(
      throws: StabilizationError.unsupportedMotionVectorPixelFormat(
        kCVPixelFormatType_32BGRA
      )
    ) {
      try StabilizationMotionVectorDecoder.decode(
        pixelBuffer,
        sourceSize: CGSize(width: 20, height: 17),
        blockSize: 4
      )
    }
  }

  #if targetEnvironment(simulator)
    @Test
    func analyzerRejectsSimulatorBeforeEnteringVideoToolbox() {
      #expect(throws: StabilizationError.unsupportedMotionEstimationEnvironment) {
        try StabilizationMotionAnalyzer(
          frameSize: CGSize(width: 320, height: 240)
        )
      }
    }
  #endif
}

private func overwriteMotionVectors(
  in pixelBuffer: CVPixelBuffer,
  cells: [(column: Int, row: Int)],
  vector: (Float16, Float16)
) throws {
  let lockStatus = CVPixelBufferLockBaseAddress(pixelBuffer, [])
  try #require(lockStatus == kCVReturnSuccess)
  defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
  let baseAddress = try #require(CVPixelBufferGetBaseAddress(pixelBuffer))
  let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)

  for cell in cells {
    let values = baseAddress.advanced(by: cell.row * bytesPerRow)
      .assumingMemoryBound(to: Float16.self)
    values[cell.column * 2] = vector.0
    values[cell.column * 2 + 1] = vector.1
  }
}

private func makeHalfFlatHalfTexturedFrame(
  width: Int,
  height: Int
) throws -> CVPixelBuffer {
  let pixelBuffer = try makePixelBuffer(
    width: width,
    height: height,
    pixelFormat: kCVPixelFormatType_32BGRA
  )
  let lockStatus = CVPixelBufferLockBaseAddress(pixelBuffer, [])
  try #require(lockStatus == kCVReturnSuccess)
  defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
  let baseAddress = try #require(CVPixelBufferGetBaseAddress(pixelBuffer))
  let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)

  for row in 0..<height {
    let bytes = baseAddress.advanced(by: row * bytesPerRow)
      .assumingMemoryBound(to: UInt8.self)
    for column in 0..<width {
      let luma: UInt8 =
        column < width / 2
        ? 127
        : ((column / 8 + row / 8).isMultiple(of: 2) ? 0 : 255)
      bytes[column * 4] = luma
      bytes[column * 4 + 1] = luma
      bytes[column * 4 + 2] = luma
      bytes[column * 4 + 3] = 255
    }
  }
  return pixelBuffer
}

private func makeMotionVectorBuffer(
  storageWidth: Int,
  storageHeight: Int,
  validWidth: Int,
  validHeight: Int,
  validVector: (Float16, Float16),
  paddingVector: (Float16, Float16),
  nonfiniteValidCell: (column: Int, row: Int)? = nil
) throws -> CVPixelBuffer {
  let pixelBuffer = try makePixelBuffer(
    width: storageWidth,
    height: storageHeight,
    pixelFormat: kCVPixelFormatType_TwoComponent16Half
  )
  let lockStatus = CVPixelBufferLockBaseAddress(pixelBuffer, [])
  try #require(lockStatus == kCVReturnSuccess)
  defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
  let baseAddress = try #require(CVPixelBufferGetBaseAddress(pixelBuffer))
  let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)

  for row in 0..<storageHeight {
    let values = baseAddress.advanced(by: row * bytesPerRow)
      .assumingMemoryBound(to: Float16.self)
    for column in 0..<storageWidth {
      let isValid = column < validWidth && row < validHeight
      let vector = isValid ? validVector : paddingVector
      values[column * 2] = vector.0
      values[column * 2 + 1] = vector.1
    }
  }
  if let nonfiniteValidCell {
    let values =
      baseAddress
      .advanced(by: nonfiniteValidCell.row * bytesPerRow)
      .assumingMemoryBound(to: Float16.self)
    values[nonfiniteValidCell.column * 2] = .nan
  }
  return pixelBuffer
}

private func makePixelBuffer(
  width: Int,
  height: Int,
  pixelFormat: OSType
) throws -> CVPixelBuffer {
  var pixelBuffer: CVPixelBuffer?
  let status = CVPixelBufferCreate(
    kCFAllocatorDefault,
    width,
    height,
    pixelFormat,
    nil,
    &pixelBuffer
  )
  try #require(status == kCVReturnSuccess)
  return try #require(pixelBuffer)
}

private func expectClose(
  _ actual: CGFloat,
  _ expected: CGFloat,
  tolerance: CGFloat = 1e-8
) {
  #expect(abs(actual - expected) <= tolerance)
}

private func expectClose(
  _ actual: Double,
  _ expected: Double,
  tolerance: Double = 1e-8
) {
  #expect(abs(actual - expected) <= tolerance)
}
