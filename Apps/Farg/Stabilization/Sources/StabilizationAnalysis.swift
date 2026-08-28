//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreMedia
import Foundation

/// Why an observation begins a camera path independent of its predecessor.
///
/// A path boundary is a planning fact, not proof of an editorial cut. The
/// distinction remains available so a future UI or diagnostic export can
/// explain why stabilization restarted without changing the planner contract.
public enum StabilizationPathBoundaryReason: Equatable, Sendable {
  /// The first decoded frame, which has no predecessor.
  case initialFrame

  /// Motion could not be estimated with sufficient spatial support.
  case trackingLoss

  /// A separate detector identified an editorial or photometric scene cut.
  case sceneCut

  /// Source timestamps stopped forming the sequence expected by the analyzer.
  case timestampDiscontinuity
}

/// Global camera motion observed between one reference frame and the next frame.
///
/// Times retain the source asset's presentation timeline. A variable-frame-rate
/// or high-frame-rate source therefore remains distinguishable from a fixed
/// 30-fps sequence throughout analysis and planning.
public struct StabilizationMotionObservation: Equatable, Sendable {

  /// Presentation time of the frame used as the motion reference.
  public let referenceTime: CMTime

  /// Presentation time of the frame described by this observation.
  public let presentationTime: CMTime

  /// Global mapping from normalized reference coordinates to current coordinates.
  public let referenceToCurrentTransform: StabilizationSimilarityTransform

  /// Robust-fit confidence from zero through one.
  public let confidence: Double

  /// Why this frame begins a camera path independent of the previous sample.
  ///
  /// `nil` means the transform continues the preceding path. For any non-`nil`
  /// reason, the planner ignores `referenceToCurrentTransform` and restarts at
  /// identity.
  public let pathBoundaryReason: StabilizationPathBoundaryReason?

  /// Whether this observation begins an independent camera-path segment.
  public var startsNewPathSegment: Bool {
    pathBoundaryReason != nil
  }

  /// Creates one validated timestamped motion observation.
  public init(
    referenceTime: CMTime,
    presentationTime: CMTime,
    referenceToCurrentTransform: StabilizationSimilarityTransform,
    confidence: Double,
    pathBoundaryReason: StabilizationPathBoundaryReason? = nil
  ) throws {
    guard referenceTime.isNumeric else {
      throw StabilizationError.invalidPresentationTime(referenceTime)
    }
    guard presentationTime.isNumeric else {
      throw StabilizationError.invalidPresentationTime(presentationTime)
    }
    guard confidence.isFinite, (0...1).contains(confidence) else {
      throw StabilizationError.invalidConfidence(confidence)
    }
    self.referenceTime = referenceTime
    self.presentationTime = presentationTime
    self.referenceToCurrentTransform = referenceToCurrentTransform
    self.confidence = confidence
    self.pathBoundaryReason = pathBoundaryReason
  }
}

/// Immutable source-derived data reused by every authored stabilization plan.
///
/// The value stores compact global observations rather than raw motion-vector
/// buffers. It can outlive the VideoToolbox session and can be safely shared by
/// Preview and Export without retaining decoder or IOSurface resources.
public struct StabilizationAnalysis: Equatable, Sendable {

  /// Display-oriented source dimensions used to normalize motion coordinates.
  public let sourceDisplaySize: CGSize

  /// The authored source timeline covered by the observations.
  public let timeRange: CMTimeRange

  /// Strictly increasing observations. The first item begins the first path.
  public let observations: [StabilizationMotionObservation]

  /// Creates validated source analysis.
  public init(
    sourceDisplaySize: CGSize,
    timeRange: CMTimeRange,
    observations: [StabilizationMotionObservation]
  ) throws {
    guard
      sourceDisplaySize.width.isFinite,
      sourceDisplaySize.height.isFinite,
      sourceDisplaySize.width > 0,
      sourceDisplaySize.height > 0
    else {
      throw StabilizationError.invalidSourceSize(sourceDisplaySize)
    }
    guard
      timeRange.isValid,
      timeRange.start.isNumeric,
      timeRange.duration.isNumeric,
      timeRange.duration > .zero
    else {
      throw StabilizationError.invalidTimeRange(timeRange)
    }
    guard let firstObservation = observations.first else {
      throw StabilizationError.missingObservations
    }
    guard firstObservation.pathBoundaryReason == .initialFrame else {
      throw StabilizationError.missingInitialPathSegment
    }

    for observation in observations {
      guard timeRange.containsTime(observation.referenceTime) else {
        throw StabilizationError.observationReferenceTimeOutsideTimeRange(
          referenceTime: observation.referenceTime,
          timeRange: timeRange
        )
      }
      guard timeRange.containsTime(observation.presentationTime) else {
        throw StabilizationError.observationPresentationTimeOutsideTimeRange(
          presentationTime: observation.presentationTime,
          timeRange: timeRange
        )
      }
    }
    guard firstObservation.referenceTime == firstObservation.presentationTime else {
      throw StabilizationError.initialObservationTimesDiffer(
        referenceTime: firstObservation.referenceTime,
        presentationTime: firstObservation.presentationTime
      )
    }

    for (previous, current) in zip(observations, observations.dropFirst()) {
      guard current.presentationTime > previous.presentationTime else {
        throw StabilizationError.nonIncreasingPresentationTime(
          previous: previous.presentationTime,
          current: current.presentationTime
        )
      }
      guard current.pathBoundaryReason != .initialFrame else {
        throw StabilizationError.repeatedInitialFrameBoundary(
          presentationTime: current.presentationTime
        )
      }
      guard
        current.pathBoundaryReason != nil
          || current.referenceTime == previous.presentationTime
      else {
        throw StabilizationError.nonAdjacentObservationReferenceTime(
          expected: previous.presentationTime,
          actual: current.referenceTime,
          presentationTime: current.presentationTime
        )
      }
    }

    self.sourceDisplaySize = sourceDisplaySize
    self.timeRange = timeRange
    self.observations = observations
  }
}
