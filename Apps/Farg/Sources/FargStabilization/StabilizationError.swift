//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreMedia
import Foundation

/// Failures raised while analyzing motion or building a stabilization plan.
///
/// Hardware failures retain their `OSStatus` so callers can distinguish an
/// unsupported device from a malformed source or an algorithmic fit failure.
public enum StabilizationError: LocalizedError, Equatable, Sendable {
  case invalidSourceSize(CGSize)
  case invalidTimeRange(CMTimeRange)
  case invalidPresentationTime(CMTime)
  /// A requested plan or render time falls outside its half-open source range.
  case requestedTimeOutsideTimeRange(
    presentationTime: CMTime,
    timeRange: CMTimeRange
  )
  case nonIncreasingPresentationTime(previous: CMTime, current: CMTime)
  /// An observation references a time outside the analysis's half-open range.
  case observationReferenceTimeOutsideTimeRange(
    referenceTime: CMTime,
    timeRange: CMTimeRange
  )
  /// An observation is presented outside the analysis's half-open range.
  case observationPresentationTimeOutsideTimeRange(
    presentationTime: CMTime,
    timeRange: CMTimeRange
  )
  /// The first observation does not reference its own presentation time.
  case initialObservationTimesDiffer(
    referenceTime: CMTime,
    presentationTime: CMTime
  )
  /// A continued path does not reference the immediately preceding observation.
  case nonAdjacentObservationReferenceTime(
    expected: CMTime,
    actual: CMTime,
    presentationTime: CMTime
  )
  case invalidConfidence(Double)
  case invalidSimilarityTransform
  /// The camera-path state-space solver encountered invalid numeric state.
  case cannotSmoothCameraPath
  case missingObservations
  /// The first observation does not explicitly begin the first camera path.
  case missingInitialPathSegment
  /// A later observation incorrectly uses the first-frame-only boundary reason.
  case repeatedInitialFrameBoundary(presentationTime: CMTime)
  case insufficientCorrespondences(Int)
  case cannotFitGlobalMotion
  case cropLimitExceeded(presentationTime: CMTime, maximumScale: Double)
  case unsupportedMotionEstimationEnvironment
  case invalidMotionEstimationFrameSize(expected: CGSize, actual: CGSize)
  case motionEstimationFramePixelFormatsDiffer(reference: OSType, current: OSType)
  case cannotCreateMotionEstimationSession(OSStatus)
  case motionEstimationFailed(OSStatus)
  case unsupportedMotionVectorPixelFormat(OSType)
  case invalidMotionVectorBuffer

  public var errorDescription: String? {
    switch self {
    case .invalidSourceSize(let size):
      return "The stabilization source size is invalid (\(size.width)×\(size.height))."
    case .invalidTimeRange(let timeRange):
      return "The stabilization source time range is invalid (\(timeRange))."
    case .invalidPresentationTime(let presentationTime):
      return "A stabilization sample has an invalid presentation time (\(presentationTime))."
    case .requestedTimeOutsideTimeRange(let presentationTime, let timeRange):
      return
        "Stabilization was requested at \(presentationTime), which is outside "
        + "the source time range \(timeRange)."
    case .nonIncreasingPresentationTime(let previous, let current):
      return
        "Stabilization samples must have increasing presentation times "
        + "(\(previous) then \(current))."
    case .observationReferenceTimeOutsideTimeRange(let referenceTime, let timeRange):
      return
        "A stabilization observation references \(referenceTime), which is outside "
        + "the analysis time range \(timeRange)."
    case .observationPresentationTimeOutsideTimeRange(
      let presentationTime,
      let timeRange
    ):
      return
        "A stabilization observation is presented at \(presentationTime), which is "
        + "outside the analysis time range \(timeRange)."
    case .initialObservationTimesDiffer(let referenceTime, let presentationTime):
      return
        "The first stabilization observation is presented at \(presentationTime), "
        + "but references \(referenceTime)."
    case .nonAdjacentObservationReferenceTime(
      let expected,
      let actual,
      let presentationTime
    ):
      return
        "The stabilization observation at \(presentationTime) references \(actual), "
        + "but the preceding observation is at \(expected)."
    case .invalidConfidence(let confidence):
      return "A stabilization confidence value is invalid (\(confidence))."
    case .invalidSimilarityTransform:
      return "A stabilization transform contains non-finite or non-invertible values."
    case .cannotSmoothCameraPath:
      return "The stabilization camera path could not be smoothed reliably."
    case .missingObservations:
      return "The source does not contain any stabilization observations."
    case .missingInitialPathSegment:
      return
        "The first stabilization observation must begin a camera-path segment "
        + "with the initial-frame boundary reason."
    case .repeatedInitialFrameBoundary(let presentationTime):
      return
        "The stabilization observation at \(presentationTime) repeats the "
        + "initial-frame boundary reason."
    case .insufficientCorrespondences(let count):
      return "Global motion requires more valid point correspondences (received \(count))."
    case .cannotFitGlobalMotion:
      return "The frame pair does not contain one reliable global camera motion."
    case .cropLimitExceeded(let presentationTime, let maximumScale):
      return
        "Stabilization at \(presentationTime.seconds) seconds requires more than the "
        + "allowed \(maximumScale)× automatic crop."
    case .unsupportedMotionEstimationEnvironment:
      return "VideoToolbox motion estimation is unavailable in iOS Simulator."
    case .invalidMotionEstimationFrameSize(let expected, let actual):
      return
        "A motion-estimation frame is \(actual.width)×\(actual.height), but the "
        + "session requires \(expected.width)×\(expected.height)."
    case .motionEstimationFramePixelFormatsDiffer(let reference, let current):
      return
        "Motion-estimation frames use different pixel formats "
        + "(\(Self.fourCharacterCode(reference)) and "
        + "\(Self.fourCharacterCode(current)))."
    case .cannotCreateMotionEstimationSession(let status):
      return "VideoToolbox couldn't create a motion-estimation session (OSStatus \(status))."
    case .motionEstimationFailed(let status):
      return "VideoToolbox couldn't finish motion estimation (OSStatus \(status))."
    case .unsupportedMotionVectorPixelFormat(let pixelFormat):
      return
        "VideoToolbox returned an unsupported motion-vector pixel format "
        + "(\(Self.fourCharacterCode(pixelFormat)))."
    case .invalidMotionVectorBuffer:
      return "VideoToolbox returned an invalid motion-vector buffer."
    }
  }

  private static func fourCharacterCode(_ value: OSType) -> String {
    let bytes = [
      UInt8((value >> 24) & 0xFF),
      UInt8((value >> 16) & 0xFF),
      UInt8((value >> 8) & 0xFF),
      UInt8(value & 0xFF),
    ]
    return String(bytes: bytes, encoding: .macOSRoman) ?? "\(value)"
  }
}
