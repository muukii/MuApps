//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation

/// Describes whether the current runtime can attempt hardware motion analysis.
///
/// A value of `true` is an environment gate rather than a hardware guarantee.
/// Physical-device callers must still create an analyzer and handle a typed
/// VideoToolbox session-creation failure. The Simulator is rejected explicitly
/// because its iOS 26 motion-estimation implementation traps during creation.
public enum StabilizationAvailability {

  /// Whether motion estimation can be attempted without entering a known trap.
  public static var canAttemptMotionEstimation: Bool {
    #if targetEnvironment(simulator)
      false
    #else
      true
    #endif
  }
}

/// Fixed spatial and hardware policy for one complete asset analysis.
///
/// Every decoded frame is converted to one display-oriented pixel-buffer size
/// before adjacent pairs enter VideoToolbox. The default keeps the longer side
/// at or below 960 pixels without upscaling. This working size does not replace
/// the original display size stored in `StabilizationAnalysis`.
public struct StabilizationAssetAnalysisConfiguration: Equatable, Sendable {

  /// Färg's default display-oriented 960-pixel analysis policy.
  public static let standard = StabilizationAssetAnalysisConfiguration(
    validatedMaximumLongDimension: 960,
    maximumShortDimension: 960,
    motionAnalyzerConfiguration: .standard
  )

  /// Maximum pixels along the display-oriented frame's longer dimension.
  public let maximumLongDimension: Int

  /// Maximum pixels along the display-oriented frame's shorter dimension.
  public let maximumShortDimension: Int

  /// VideoToolbox motion-estimation and robust-fit policy.
  public let motionAnalyzerConfiguration: StabilizationMotionAnalyzerConfiguration

  /// Creates a validated display-oriented analysis policy.
  public init(
    maximumLongDimension: Int = 960,
    maximumShortDimension: Int = 960,
    motionAnalyzerConfiguration: StabilizationMotionAnalyzerConfiguration = .standard
  ) throws {
    guard
      maximumLongDimension > 0,
      maximumShortDimension > 0,
      maximumLongDimension >= maximumShortDimension,
      maximumLongDimension <= Int(UInt32.max),
      maximumShortDimension <= Int(UInt32.max)
    else {
      throw StabilizationAssetAnalysisError.invalidFrameLimits(
        maximumLongDimension: maximumLongDimension,
        maximumShortDimension: maximumShortDimension
      )
    }
    self.init(
      validatedMaximumLongDimension: maximumLongDimension,
      maximumShortDimension: maximumShortDimension,
      motionAnalyzerConfiguration: motionAnalyzerConfiguration
    )
  }

  private init(
    validatedMaximumLongDimension maximumLongDimension: Int,
    maximumShortDimension: Int,
    motionAnalyzerConfiguration: StabilizationMotionAnalyzerConfiguration
  ) {
    self.maximumLongDimension = maximumLongDimension
    self.maximumShortDimension = maximumShortDimension
    self.motionAnalyzerConfiguration = motionAnalyzerConfiguration
  }
}

/// Monotonic progress emitted while an asset's decoded frames are analyzed.
///
/// The estimated count is advisory because variable-frame-rate files do not
/// promise that nominal frame rate multiplied by duration equals sample count.
/// `fractionCompleted` uses source timeline progress and is emitted as exactly
/// one after the reader reaches completion.
public struct StabilizationAssetAnalysisProgress: Equatable, Sendable {

  /// Number of source samples that have produced observations.
  public let completedFrameCount: Int

  /// Best-effort total derived from nominal frame rate, when available.
  public let estimatedFrameCount: Int?

  /// Timeline completion from zero through one.
  public let fractionCompleted: Double

  /// Creates one progress snapshot.
  ///
  /// This initializer is public so an application can substitute a deterministic
  /// analysis operation in tests without constructing VideoToolbox resources.
  public init(
    completedFrameCount: Int,
    estimatedFrameCount: Int?,
    fractionCompleted: Double
  ) {
    self.completedFrameCount = completedFrameCount
    self.estimatedFrameCount = estimatedFrameCount
    self.fractionCompleted = fractionCompleted
  }
}

/// Decodes one asset and derives reusable global-motion analysis.
///
/// The analyzer reads every sample from the first video track in presentation
/// order. It does not resample, drop, or synthesize timestamps, so HFR and VFR
/// cadence remain available to the planner. At most five adjacent pairs are
/// outstanding, and only compact value observations survive completion.
public struct StabilizationAssetAnalyzer: Sendable {

  // Five requests retain at most six adjacent 960px BGRA frames while leaving
  // one observed device CPU core available for UI and system responsiveness.
  private static let maximumInFlightPairCount = 5

  /// Spatial and hardware policy captured for this analysis operation.
  public let configuration: StabilizationAssetAnalysisConfiguration

  private let makePairAnalyzer: StabilizationFramePairAnalyzerFactory
  private let canAttemptMotionEstimation: @Sendable () -> Bool

  /// Creates an asset analyzer with Färg's default 960-pixel working geometry.
  public init(
    configuration: StabilizationAssetAnalysisConfiguration = .standard
  ) {
    self.configuration = configuration
    self.makePairAnalyzer = { frameSize, analyzerConfiguration in
      try StabilizationMotionAnalyzer(
        frameSize: frameSize,
        configuration: analyzerConfiguration
      )
    }
    self.canAttemptMotionEstimation = {
      StabilizationAvailability.canAttemptMotionEstimation
    }
  }

  init(
    configuration: StabilizationAssetAnalysisConfiguration = .standard,
    makePairAnalyzer: @escaping StabilizationFramePairAnalyzerFactory,
    canAttemptMotionEstimation: @escaping @Sendable () -> Bool = {
      StabilizationAvailability.canAttemptMotionEstimation
    }
  ) {
    self.configuration = configuration
    self.makePairAnalyzer = makePairAnalyzer
    self.canAttemptMotionEstimation = canAttemptMotionEstimation
  }

  /// Analyzes every decoded sample from the asset's first video track.
  ///
  /// - Parameters:
  ///   - asset: Source whose authored video-track timeline must be retained.
  ///   - progress: Optional callback invoked on the analysis task's executor.
  ///     UI callers should explicitly hop to `MainActor` before mutating state.
  /// - Returns: Immutable observations in the asset track's presentation time.
  public func analyze(
    asset: AVAsset,
    progress: (@Sendable (StabilizationAssetAnalysisProgress) -> Void)? = nil
  ) async throws -> StabilizationAnalysis {
    guard canAttemptMotionEstimation() else {
      throw StabilizationError.unsupportedMotionEstimationEnvironment
    }
    try Task.checkCancellation()

    let tracks = try await asset.loadTracks(withMediaType: .video)
    try Task.checkCancellation()
    guard let track = tracks.first else {
      throw StabilizationAssetAnalysisError.missingVideoTrack
    }

    // AVAssetTrack is not Sendable. Load properties sequentially so one track
    // instance never enters concurrent child work.
    let timeRange = try await track.load(.timeRange)
    let naturalSize = try await track.load(.naturalSize)
    let preferredTransform = try await track.load(.preferredTransform)
    let nominalFrameRate = try await track.load(.nominalFrameRate)
    try Task.checkCancellation()

    guard
      timeRange.isValid,
      timeRange.start.isNumeric,
      timeRange.duration.isNumeric,
      timeRange.duration > .zero
    else {
      throw StabilizationError.invalidTimeRange(timeRange)
    }

    let geometry = try StabilizationAssetAnalysisGeometry.resolve(
      naturalSize: naturalSize,
      preferredTransform: preferredTransform,
      configuration: configuration
    )
    let pairAnalyzer = try makePairAnalyzer(
      geometry.analysisFrameSize,
      configuration.motionAnalyzerConfiguration
    )
    let converter = try StabilizationAnalysisFrameConverter(geometry: geometry)
    let reader: AVAssetReader
    do {
      reader = try AVAssetReader(asset: asset)
    } catch {
      throw StabilizationAssetAnalysisError.cannotCreateAssetReader(
        Self.errorCode(error)
      )
    }
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String:
          Int(kCVPixelFormatType_32BGRA),
        kCVPixelBufferIOSurfacePropertiesKey as String:
          [:] as [String: String],
      ]
    )
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else {
      throw StabilizationAssetAnalysisError.cannotAddAssetReaderOutput
    }
    reader.add(output)
    guard reader.startReading() else {
      throw StabilizationAssetAnalysisError.cannotStartAssetReader(
        Self.errorCode(reader.error)
      )
    }
    let estimatedFrameCount = Self.estimatedFrameCount(
      timeRange: timeRange,
      nominalFrameRate: nominalFrameRate
    )
    let assetReaderReference = StabilizationUncheckedAssetReaderReference(reader)
    let cancellationHandle = StabilizationCancellationHandle {
      assetReaderReference.reader.cancelReading()
    }

    return try await withTaskCancellationHandler {
      defer {
        if reader.status == .reading {
          cancellationHandle.cancel()
        } else {
          cancellationHandle.finish()
        }
      }

      do {
        let result = try await StabilizationBoundedAnalysis.run(
          maximumInFlightPairCount: Self.maximumInFlightPairCount,
          analyzer: pairAnalyzer,
          nextFrame: {
            guard let sampleBuffer = output.copyNextSampleBuffer() else {
              return nil
            }
            guard let decodedPixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
              throw StabilizationAssetAnalysisError.missingDecodedPixelBuffer
            }
            return try converter.makeFrame(
              from: decodedPixelBuffer,
              presentationTime: CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            )
          },
          didCompleteFrame: { completedFrameCount, presentationTime in
            progress?(
              StabilizationAssetAnalysisProgress(
                completedFrameCount: completedFrameCount,
                estimatedFrameCount: estimatedFrameCount,
                fractionCompleted: Self.timelineProgress(
                  presentationTime: presentationTime,
                  timeRange: timeRange
                )
              )
            )
          }
        )
        try Task.checkCancellation()
        guard reader.status == .completed else {
          if Task.isCancelled || reader.status == .cancelled {
            throw CancellationError()
          }
          throw StabilizationAssetAnalysisError.assetReaderFailed(
            Self.errorCode(reader.error)
          )
        }

        let analysis = try StabilizationAnalysis(
          sourceDisplaySize: geometry.sourceDisplaySize,
          timeRange: timeRange,
          observations: result.observations
        )
        progress?(
          StabilizationAssetAnalysisProgress(
            completedFrameCount: result.completedFrameCount,
            estimatedFrameCount: estimatedFrameCount,
            fractionCompleted: 1
          )
        )
        return analysis
      } catch is CancellationError {
        cancellationHandle.cancel()
        throw CancellationError()
      }
    } onCancel: {
      // AVAssetReader's cancellation API is synchronous and documented to
      // unblock a pending sample copy. The lock guarantees the native reader
      // receives this transition no more than once across every exit path.
      cancellationHandle.cancel()
    }
  }

  private static func timelineProgress(
    presentationTime: CMTime,
    timeRange: CMTimeRange
  ) -> Double {
    let elapsed = (presentationTime - timeRange.start).seconds
    let duration = timeRange.duration.seconds
    guard elapsed.isFinite, duration.isFinite, duration > 0 else { return 0 }
    return min(max(elapsed / duration, 0), 1)
  }

  private static func estimatedFrameCount(
    timeRange: CMTimeRange,
    nominalFrameRate: Float
  ) -> Int? {
    let estimate = timeRange.duration.seconds * Double(nominalFrameRate)
    guard estimate.isFinite, estimate > 0, estimate <= Double(Int.max) else {
      return nil
    }
    return max(Int(estimate.rounded()), 1)
  }

  private static func errorCode(_ error: (any Error)?) -> Int {
    guard let error else { return 0 }
    return (error as NSError).code
  }
}

/// Owns the one legal cancellation transition for a running asset reader.
///
/// AVAssetReader is an Objective-C reference without a Sendable declaration,
/// while `withTaskCancellationHandler` requires a Sendable cancellation
/// closure. The lock protects both cross-thread access and exactly-once native
/// cancellation; no reader reference escapes this narrowly audited boundary.
final class StabilizationCancellationHandle: @unchecked Sendable {
  private let lock = NSLock()
  private var cancellation: (@Sendable () -> Void)?

  init(cancellation: @escaping @Sendable () -> Void) {
    self.cancellation = cancellation
  }

  func cancel() {
    let cancellation = lock.withLock {
      let cancellation = self.cancellation
      self.cancellation = nil
      return cancellation
    }
    cancellation?()
  }

  func finish() {
    lock.withLock {
      cancellation = nil
    }
  }
}

/// Audited Sendable ownership used only by the reader cancellation callback.
private final class StabilizationUncheckedAssetReaderReference: @unchecked Sendable {
  let reader: AVAssetReader

  init(_ reader: AVAssetReader) {
    self.reader = reader
  }
}

typealias StabilizationFramePairAnalyzerFactory =
  @Sendable (
    _ frameSize: CGSize,
    _ configuration: StabilizationMotionAnalyzerConfiguration
  ) throws -> any StabilizationFramePairAnalyzing

protocol StabilizationFramePairAnalyzing: Sendable {
  func makeInitialObservation(
    at presentationTime: CMTime
  ) async throws -> StabilizationMotionObservation

  func submit(
    referenceFrame: CVReadOnlyPixelBuffer,
    referenceTime: CMTime,
    currentFrame: CVReadOnlyPixelBuffer,
    presentationTime: CMTime,
    currentFrameWillBeNextReference: Bool
  ) async throws -> StabilizationFramePairRequest

  func completeFrames() async throws
}

extension StabilizationMotionAnalyzer: StabilizationFramePairAnalyzing {}

struct StabilizationDecodedAnalysisFrame: Sendable {
  let pixelBuffer: CVReadOnlyPixelBuffer
  let presentationTime: CMTime
}

struct StabilizationAnalysisAccumulator {

  let sourceDisplaySize: CGSize
  let timeRange: CMTimeRange

  private(set) var completedFrameCount = 0
  private var referenceFrame: StabilizationDecodedAnalysisFrame?
  private var observations: [StabilizationMotionObservation] = []

  init(sourceDisplaySize: CGSize, timeRange: CMTimeRange) {
    self.sourceDisplaySize = sourceDisplaySize
    self.timeRange = timeRange
  }

  mutating func append(
    _ frame: StabilizationDecodedAnalysisFrame,
    using analyzer: any StabilizationFramePairAnalyzing
  ) async throws {
    try Task.checkCancellation()
    guard frame.presentationTime.isNumeric else {
      throw StabilizationError.invalidPresentationTime(frame.presentationTime)
    }

    let observation: StabilizationMotionObservation
    if let referenceFrame {
      guard frame.presentationTime > referenceFrame.presentationTime else {
        throw StabilizationError.nonIncreasingPresentationTime(
          previous: referenceFrame.presentationTime,
          current: frame.presentationTime
        )
      }
      let request = try await analyzer.submit(
        referenceFrame: referenceFrame.pixelBuffer,
        referenceTime: referenceFrame.presentationTime,
        currentFrame: frame.pixelBuffer,
        presentationTime: frame.presentationTime,
        // The streaming reader does not know whether another source sample
        // exists, so it cannot truthfully promise VideoToolbox frame reuse.
        currentFrameWillBeNextReference: false
      )
      let input = try await request.value()
      observation = try input.makeObservation()
    } else {
      observation = try await analyzer.makeInitialObservation(
        at: frame.presentationTime
      )
    }
    observations.append(observation)
    referenceFrame = frame
    completedFrameCount += 1
  }

  func makeAnalysis() throws -> StabilizationAnalysis {
    try StabilizationAnalysis(
      sourceDisplaySize: sourceDisplaySize,
      timeRange: timeRange,
      observations: observations
    )
  }
}

/// Runs a streaming, bounded set of pair requests and restores source order.
enum StabilizationBoundedAnalysis {

  struct Result: Sendable {
    let observations: [StabilizationMotionObservation]
    let completedFrameCount: Int
  }

  static func run(
    maximumInFlightPairCount: Int,
    analyzer: any StabilizationFramePairAnalyzing,
    nextFrame: () throws -> StabilizationDecodedAnalysisFrame?,
    didCompleteFrame: (Int, CMTime) -> Void = { _, _ in }
  ) async throws -> Result {
    precondition(maximumInFlightPairCount > 0)

    return try await withTaskCancellationHandler {
      try await withThrowingTaskGroup(
        of: (Int, StabilizationMotionObservation).self
      ) { group in
        var observationsByIndex: [Int: StabilizationMotionObservation] = [:]
        var completedFrameCount = 0
        var inFlightPairCount = 0
        var previousFrame: StabilizationDecodedAnalysisFrame?
        var nextIndex = 0
        var latestProgressTime: CMTime?

        func record(_ indexedObservation: (Int, StabilizationMotionObservation)) {
          observationsByIndex[indexedObservation.0] = indexedObservation.1
          completedFrameCount += 1
          let progressTime = max(
            latestProgressTime ?? indexedObservation.1.presentationTime,
            indexedObservation.1.presentationTime
          )
          latestProgressTime = progressTime
          didCompleteFrame(
            completedFrameCount,
            progressTime
          )
        }

        do {
          while let frame = try nextFrame() {
            try Task.checkCancellation()
            guard frame.presentationTime.isNumeric else {
              throw StabilizationError.invalidPresentationTime(frame.presentationTime)
            }

            if let previousFrame {
              guard frame.presentationTime > previousFrame.presentationTime else {
                throw StabilizationError.nonIncreasingPresentationTime(
                  previous: previousFrame.presentationTime,
                  current: frame.presentationTime
                )
              }
              if inFlightPairCount == maximumInFlightPairCount,
                let completed = try await group.next()
              {
                inFlightPairCount -= 1
                record(completed)
              }
              let request = try await analyzer.submit(
                referenceFrame: previousFrame.pixelBuffer,
                referenceTime: previousFrame.presentationTime,
                currentFrame: frame.pixelBuffer,
                presentationTime: frame.presentationTime,
                currentFrameWillBeNextReference: false
              )
              let index = nextIndex
              group.addTask {
                let input = try await request.value()
                try Task.checkCancellation()
                return (index, try input.makeObservation())
              }
              inFlightPairCount += 1
            } else {
              record(
                (
                  nextIndex,
                  try await analyzer.makeInitialObservation(
                    at: frame.presentationTime
                  )
                )
              )
            }
            previousFrame = frame
            nextIndex += 1
          }

          try await analyzer.completeFrames()
          while let completed = try await group.next() {
            inFlightPairCount -= 1
            record(completed)
          }
        } catch {
          // VideoToolbox has no per-request cancellation. Drain before leaving
          // the task group so every native callback can release its frame pair.
          try? await analyzer.completeFrames()
          throw error
        }

        let observations = try (0..<nextIndex).map { index in
          guard let observation = observationsByIndex[index] else {
            throw StabilizationError.missingObservations
          }
          return observation
        }
        return Result(
          observations: observations,
          completedFrameCount: completedFrameCount
        )
      }
    } onCancel: {
      // Cancellation handlers are synchronous. One bounded cleanup task is
      // required to enter the analyzer actor and unblock native callbacks.
      Task {
        try? await analyzer.completeFrames()
      }
    }
  }
}

struct StabilizationAssetAnalysisGeometry {
  let sourceDisplaySize: CGSize
  let analysisFrameSize: CGSize
  let sourceToAnalysisTransform: CGAffineTransform

  static func resolve(
    naturalSize: CGSize,
    preferredTransform: CGAffineTransform,
    configuration: StabilizationAssetAnalysisConfiguration
  ) throws -> Self {
    let encodedSize = CGSize(
      width: abs(naturalSize.width).rounded(),
      height: abs(naturalSize.height).rounded()
    )
    guard
      encodedSize.width.isFinite,
      encodedSize.height.isFinite,
      encodedSize.width > 0,
      encodedSize.height > 0
    else {
      throw StabilizationError.invalidSourceSize(naturalSize)
    }

    let sourceRect = CGRect(origin: .zero, size: encodedSize)
    let transformedRect = sourceRect.applying(preferredTransform)
    let sourceDisplaySize = CGSize(
      width: abs(transformedRect.width).rounded(),
      height: abs(transformedRect.height).rounded()
    )
    guard
      sourceDisplaySize.width.isFinite,
      sourceDisplaySize.height.isFinite,
      sourceDisplaySize.width > 0,
      sourceDisplaySize.height > 0
    else {
      throw StabilizationError.invalidSourceSize(sourceDisplaySize)
    }

    let normalizedTrackTransform = preferredTransform.concatenating(
      CGAffineTransform(
        translationX: -transformedRect.minX,
        y: -transformedRect.minY
      )
    )
    let sourceCoordinateFlip = CGAffineTransform(
      a: 1,
      b: 0,
      c: 0,
      d: -1,
      tx: 0,
      ty: encodedSize.height
    )
    let destinationCoordinateFlip = CGAffineTransform(
      a: 1,
      b: 0,
      c: 0,
      d: -1,
      tx: 0,
      ty: sourceDisplaySize.height
    )
    let sourceToDisplayTransform =
      sourceCoordinateFlip
      .concatenating(normalizedTrackTransform)
      .concatenating(destinationCoordinateFlip)

    let longerDimension = max(
      sourceDisplaySize.width,
      sourceDisplaySize.height
    )
    let shorterDimension = min(
      sourceDisplaySize.width,
      sourceDisplaySize.height
    )
    let fitScale = min(
      1,
      Double(configuration.maximumLongDimension) / longerDimension,
      Double(configuration.maximumShortDimension) / shorterDimension
    )
    let analysisFrameSize = CGSize(
      width: Self.positiveEvenFloor(sourceDisplaySize.width * fitScale),
      height: Self.positiveEvenFloor(sourceDisplaySize.height * fitScale)
    )
    guard analysisFrameSize.width >= 2, analysisFrameSize.height >= 2 else {
      throw StabilizationError.invalidSourceSize(sourceDisplaySize)
    }
    let displayToAnalysisTransform = CGAffineTransform(
      scaleX: analysisFrameSize.width / sourceDisplaySize.width,
      y: analysisFrameSize.height / sourceDisplaySize.height
    )

    return Self(
      sourceDisplaySize: sourceDisplaySize,
      analysisFrameSize: analysisFrameSize,
      sourceToAnalysisTransform:
        sourceToDisplayTransform.concatenating(displayToAnalysisTransform)
    )
  }

  private static func positiveEvenFloor(_ dimension: Double) -> Double {
    floor(dimension / 2) * 2
  }
}

private struct StabilizationAnalysisFrameConverter {
  let geometry: StabilizationAssetAnalysisGeometry

  private let context = CIContext(options: [
    .cacheIntermediates: false
  ])
  private let colorSpace = CGColorSpaceCreateDeviceRGB()
  private let pool: CVMutablePixelBuffer.Pool

  init(geometry: StabilizationAssetAnalysisGeometry) throws {
    var attributes = CVPixelBufferCreationAttributes(
      pixelFormatType: CVPixelFormatType(rawValue: kCVPixelFormatType_32BGRA),
      size: CVImageSize(
        width: Int(geometry.analysisFrameSize.width),
        height: Int(geometry.analysisFrameSize.height)
      ),
      compatibility: [.metalTexture]
    )
    attributes.backing = .ioSurfaceWithProperties([:])
    do {
      self.pool = try CVMutablePixelBuffer.Pool(
        pixelBufferAttributes: attributes,
        configuration: .init(minimumBufferCount: 3)
      )
    } catch {
      throw StabilizationAssetAnalysisError.cannotCreatePixelBufferPool(
        Self.statusCode(error)
      )
    }
    self.geometry = geometry
  }

  func makeFrame(
    from decodedPixelBuffer: CVPixelBuffer,
    presentationTime: CMTime
  ) throws -> StabilizationDecodedAnalysisFrame {
    let mutablePixelBuffer: CVMutablePixelBuffer
    do {
      mutablePixelBuffer = try pool.makeMutablePixelBuffer()
    } catch {
      throw StabilizationAssetAnalysisError.cannotCreatePixelBuffer(
        Self.statusCode(error)
      )
    }

    let renderExtent = CGRect(origin: .zero, size: geometry.analysisFrameSize)
    let image = CIImage(cvPixelBuffer: decodedPixelBuffer)
      .transformed(by: geometry.sourceToAnalysisTransform)
      .cropped(to: renderExtent)
    mutablePixelBuffer.withUnsafeBuffer { pixelBuffer in
      context.render(
        image,
        to: pixelBuffer,
        bounds: renderExtent,
        colorSpace: colorSpace
      )
    }
    return StabilizationDecodedAnalysisFrame(
      pixelBuffer: CVReadOnlyPixelBuffer(mutablePixelBuffer),
      presentationTime: presentationTime
    )
  }

  private static func statusCode(_ error: any Error) -> CVReturn {
    (error as? CVError)?.rawValue ?? kCVReturnError
  }
}
