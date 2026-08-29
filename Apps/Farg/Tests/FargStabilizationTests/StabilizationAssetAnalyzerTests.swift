//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import Testing

@testable import FargStabilization

@Suite("Stabilization asset analysis")
struct StabilizationAssetAnalyzerTests {

  #if targetEnvironment(simulator)
    @Test
    func simulatorIsRejectedByThePublicEnvironmentGate() {
      #expect(StabilizationAvailability.canAttemptMotionEstimation == false)
    }
  #endif

  @Test
  func standardGeometryDownscalesLandscapeToAnEven960PixelLongSide() throws {
    let geometry = try StabilizationAssetAnalysisGeometry.resolve(
      naturalSize: CGSize(width: 3_840, height: 2_160),
      preferredTransform: .identity,
      configuration: .standard
    )

    #expect(geometry.sourceDisplaySize == CGSize(width: 3_840, height: 2_160))
    #expect(geometry.analysisFrameSize == CGSize(width: 960, height: 540))
    expectMappedBounds(
      geometry,
      encodedSize: CGSize(width: 3_840, height: 2_160)
    )
  }

  @Test
  func preferredRotationProducesPortraitDisplayAndAnalysisGeometry() throws {
    let encodedSize = CGSize(width: 1_920, height: 1_080)
    let geometry = try StabilizationAssetAnalysisGeometry.resolve(
      naturalSize: encodedSize,
      preferredTransform: CGAffineTransform(
        a: 0,
        b: 1,
        c: -1,
        d: 0,
        tx: encodedSize.height,
        ty: 0
      ),
      configuration: .standard
    )

    #expect(geometry.sourceDisplaySize == CGSize(width: 1_080, height: 1_920))
    #expect(geometry.analysisFrameSize == CGSize(width: 540, height: 960))
    expectMappedBounds(geometry, encodedSize: encodedSize)
  }

  @Test
  func preferredMirrorIsNormalizedIntoThePositiveAnalysisExtent() throws {
    let encodedSize = CGSize(width: 1_920, height: 1_080)
    let geometry = try StabilizationAssetAnalysisGeometry.resolve(
      naturalSize: encodedSize,
      preferredTransform: CGAffineTransform(
        a: -1,
        b: 0,
        c: 0,
        d: 1,
        tx: encodedSize.width,
        ty: 0
      ),
      configuration: .standard
    )

    #expect(geometry.sourceDisplaySize == encodedSize)
    #expect(geometry.analysisFrameSize == CGSize(width: 960, height: 540))
    expectMappedBounds(geometry, encodedSize: encodedSize)
  }

  @Test
  func analysisGeometryNeverUpscalesAndFloorsOddDimensionsToEvenPixels() throws {
    let evenGeometry = try StabilizationAssetAnalysisGeometry.resolve(
      naturalSize: CGSize(width: 640, height: 360),
      preferredTransform: .identity,
      configuration: .standard
    )
    let oddGeometry = try StabilizationAssetAnalysisGeometry.resolve(
      naturalSize: CGSize(width: 641, height: 359),
      preferredTransform: .identity,
      configuration: .standard
    )

    #expect(evenGeometry.analysisFrameSize == CGSize(width: 640, height: 360))
    #expect(oddGeometry.sourceDisplaySize == CGSize(width: 641, height: 359))
    #expect(oddGeometry.analysisFrameSize == CGSize(width: 640, height: 358))
  }

  @Test
  func sequentialAnalysisPreservesIrregularSourcePTSUsingAnInjectedPairAnalyzer() async throws {
    let presentationTimes = [
      CMTime(value: 0, timescale: 120),
      CMTime(value: 1, timescale: 120),
      CMTime(value: 3, timescale: 120),
    ]
    let pairAnalyzer = RecordingPairAnalyzer()
    var accumulator = StabilizationAnalysisAccumulator(
      sourceDisplaySize: CGSize(width: 32, height: 64),
      timeRange: CMTimeRange(
        start: .zero,
        duration: CMTime(value: 4, timescale: 120)
      )
    )

    for presentationTime in presentationTimes {
      try await accumulator.append(
        StabilizationDecodedAnalysisFrame(
          pixelBuffer: try makeReadOnlyPixelBuffer(width: 32, height: 64),
          presentationTime: presentationTime
        ),
        using: pairAnalyzer
      )
    }
    let analysis = try accumulator.makeAnalysis()

    #expect(analysis.sourceDisplaySize == CGSize(width: 32, height: 64))
    #expect(analysis.observations.count == 3)
    #expect(analysis.observations.map(\.presentationTime) == presentationTimes)
    let pairCalls = await pairAnalyzer.pairCalls
    #expect(
      pairCalls.map(\.referenceTime)
        == Array(presentationTimes.dropLast())
    )
    #expect(
      pairCalls.map(\.presentationTime)
        == Array(presentationTimes.dropFirst())
    )
    #expect(
      pairCalls.allSatisfy {
        $0.referenceFrameSize == CGSize(width: 32, height: 64)
          && $0.currentFrameSize == CGSize(width: 32, height: 64)
          && $0.currentFrameWillBeNextReference == false
      }
    )
  }

  @Test
  func cancellationHandleRunsItsSynchronousCancellationExactlyOnce() {
    let recorder = CancellationRecorder()
    let handle = StabilizationCancellationHandle {
      recorder.recordCancellation()
    }

    handle.cancel()
    handle.cancel()
    handle.finish()

    #expect(recorder.cancellationCount == 1)
  }

  @Test
  func boundedAnalysisCapsInFlightWorkAndRestoresPTSOrder() async throws {
    let analyzer = DelayedPairAnalyzer(
      delayByPairIndex: [
        0: .milliseconds(60),
        1: .milliseconds(5),
        2: .milliseconds(20),
        3: .milliseconds(40),
        4: .milliseconds(50),
      ]
    )
    let times = (0..<7).map { CMTime(value: CMTimeValue($0), timescale: 120) }
    let frames = try times.map {
      StabilizationDecodedAnalysisFrame(
        pixelBuffer: try makeReadOnlyPixelBuffer(width: 32, height: 64),
        presentationTime: $0
      )
    }
    var nextFrameIndex = 0
    var progressTimes: [CMTime] = []

    let result = try await StabilizationBoundedAnalysis.run(
      maximumInFlightPairCount: 5,
      analyzer: analyzer,
      nextFrame: {
        guard nextFrameIndex < frames.count else { return nil }
        defer { nextFrameIndex += 1 }
        return frames[nextFrameIndex]
      },
      didCompleteFrame: { _, presentationTime in
        progressTimes.append(presentationTime)
      }
    )

    #expect(await analyzer.maximumObservedInFlightCount == 5)
    #expect(await analyzer.submittedPresentationTimes == Array(times.dropFirst()))
    #expect(await analyzer.completionPairIndices.first == 1)
    #expect(await analyzer.completionPairIndices != Array(0..<6))
    #expect(result.observations.map(\.presentationTime) == times)
    #expect(zip(progressTimes, progressTimes.dropFirst()).allSatisfy { $0 <= $1 })
  }

  @Test
  func cancellationDrainsSubmittedPairRequests() async throws {
    let analyzer = DelayedPairAnalyzer(
      delayByPairIndex: [0: .seconds(5), 1: .seconds(5), 2: .seconds(5)]
    )
    let frames = try (0..<5).map {
      StabilizationDecodedAnalysisFrame(
        pixelBuffer: try makeReadOnlyPixelBuffer(width: 32, height: 64),
        presentationTime: CMTime(value: CMTimeValue($0), timescale: 120)
      )
    }
    let frameSource = FrameSource(frames: frames)
    let task = Task {
      try await StabilizationBoundedAnalysis.run(
        maximumInFlightPairCount: 5,
        analyzer: analyzer,
        nextFrame: { frameSource.next() }
      )
    }

    await analyzer.waitUntilSubmitted(count: 4)
    task.cancel()
    let result = await task.result

    switch result {
    case .success:
      Issue.record("Cancelled bounded analysis unexpectedly succeeded.")
    case .failure(let error):
      #expect(error is CancellationError)
    }
    #expect(await analyzer.completeFramesCallCount >= 1)
  }
}

private func expectMappedBounds(
  _ geometry: StabilizationAssetAnalysisGeometry,
  encodedSize: CGSize
) {
  let mappedBounds = CGRect(origin: .zero, size: encodedSize)
    .applying(geometry.sourceToAnalysisTransform)
  expectClose(mappedBounds.minX, 0)
  expectClose(mappedBounds.minY, 0)
  expectClose(mappedBounds.width, geometry.analysisFrameSize.width)
  expectClose(mappedBounds.height, geometry.analysisFrameSize.height)
}

private func expectClose(
  _ actual: Double,
  _ expected: Double,
  tolerance: Double = 1e-9
) {
  #expect(abs(actual - expected) <= tolerance)
}

private func makeReadOnlyPixelBuffer(
  width: Int,
  height: Int
) throws -> CVReadOnlyPixelBuffer {
  var attributes = CVPixelBufferCreationAttributes(
    pixelFormatType: CVPixelFormatType(rawValue: kCVPixelFormatType_32BGRA),
    size: CVImageSize(width: width, height: height)
  )
  attributes.backing = .ioSurfaceWithProperties([:])
  let mutablePixelBuffer = try CVMutablePixelBuffer(attributes)
  return CVReadOnlyPixelBuffer(mutablePixelBuffer)
}

private actor RecordingPairAnalyzer: StabilizationFramePairAnalyzing {

  struct PairCall: Equatable, Sendable {
    let referenceTime: CMTime
    let presentationTime: CMTime
    let referenceFrameSize: CGSize
    let currentFrameSize: CGSize
    let currentFrameWillBeNextReference: Bool
  }

  private(set) var pairCalls: [PairCall] = []

  func makeInitialObservation(
    at presentationTime: CMTime
  ) throws -> StabilizationMotionObservation {
    try StabilizationMotionObservation(
      referenceTime: presentationTime,
      presentationTime: presentationTime,
      referenceToCurrentTransform: .identity,
      confidence: 1,
      pathBoundaryReason: .initialFrame
    )
  }

  func submit(
    referenceFrame: CVReadOnlyPixelBuffer,
    referenceTime: CMTime,
    currentFrame: CVReadOnlyPixelBuffer,
    presentationTime: CMTime,
    currentFrameWillBeNextReference: Bool
  ) throws -> StabilizationFramePairRequest {
    pairCalls.append(
      PairCall(
        referenceTime: referenceTime,
        presentationTime: presentationTime,
        referenceFrameSize: size(of: referenceFrame),
        currentFrameSize: size(of: currentFrame),
        currentFrameWillBeNextReference: currentFrameWillBeNextReference
      )
    )
    return .completed(
      StabilizationFramePairInput(
        referenceTime: referenceTime,
        presentationTime: presentationTime,
        correspondences: []
      )
    )
  }

  func completeFrames() {}

  private func size(of pixelBuffer: CVReadOnlyPixelBuffer) -> CGSize {
    pixelBuffer.withUnsafeBuffer { buffer in
      CGSize(
        width: CVPixelBufferGetWidth(buffer),
        height: CVPixelBufferGetHeight(buffer)
      )
    }
  }
}

private final class CancellationRecorder: @unchecked Sendable {
  private let lock = NSLock()
  private var storage = 0

  var cancellationCount: Int {
    lock.withLock { storage }
  }

  func recordCancellation() {
    lock.withLock { storage += 1 }
  }
}

private final class FrameSource: @unchecked Sendable {
  private let lock = NSLock()
  private let frames: [StabilizationDecodedAnalysisFrame]
  private var index = 0

  init(frames: [StabilizationDecodedAnalysisFrame]) {
    self.frames = frames
  }

  func next() -> StabilizationDecodedAnalysisFrame? {
    lock.withLock {
      guard index < frames.count else { return nil }
      defer { index += 1 }
      return frames[index]
    }
  }
}

private actor DelayedPairAnalyzer: StabilizationFramePairAnalyzing {
  let delayByPairIndex: [Int: Duration]
  private(set) var submittedPresentationTimes: [CMTime] = []
  private(set) var completionPairIndices: [Int] = []
  private(set) var maximumObservedInFlightCount = 0
  private(set) var completeFramesCallCount = 0
  private var inFlightCount = 0
  private var submissionWaiters: [(Int, CheckedContinuation<Void, Never>)] = []

  init(delayByPairIndex: [Int: Duration]) {
    self.delayByPairIndex = delayByPairIndex
  }

  func makeInitialObservation(
    at presentationTime: CMTime
  ) throws -> StabilizationMotionObservation {
    try StabilizationMotionObservation(
      referenceTime: presentationTime,
      presentationTime: presentationTime,
      referenceToCurrentTransform: .identity,
      confidence: 1,
      pathBoundaryReason: .initialFrame
    )
  }

  func submit(
    referenceFrame: CVReadOnlyPixelBuffer,
    referenceTime: CMTime,
    currentFrame: CVReadOnlyPixelBuffer,
    presentationTime: CMTime,
    currentFrameWillBeNextReference: Bool
  ) -> StabilizationFramePairRequest {
    let pairIndex = submittedPresentationTimes.count
    submittedPresentationTimes.append(presentationTime)
    inFlightCount += 1
    maximumObservedInFlightCount = max(maximumObservedInFlightCount, inFlightCount)
    let readyWaiters = submissionWaiters.filter { $0.0 <= submittedPresentationTimes.count }
    submissionWaiters.removeAll { $0.0 <= submittedPresentationTimes.count }
    readyWaiters.forEach { $0.1.resume() }
    let delay = delayByPairIndex[pairIndex] ?? .milliseconds(1)
    return StabilizationFramePairRequest { [self] in
      try await Task.sleep(for: delay)
      await recordCompletion(pairIndex: pairIndex)
      return StabilizationFramePairInput(
        referenceTime: referenceTime,
        presentationTime: presentationTime,
        correspondences: []
      )
    }
  }

  func completeFrames() {
    completeFramesCallCount += 1
  }

  func waitUntilSubmitted(count: Int) async {
    guard submittedPresentationTimes.count < count else { return }
    await withCheckedContinuation { continuation in
      submissionWaiters.append((count, continuation))
    }
  }

  private func recordCompletion(pairIndex: Int) {
    inFlightCount -= 1
    completionPairIndices.append(pairIndex)
  }
}
