//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreMedia
import Foundation

/// Derives smoothed corrections and conservative path-segment crop from analysis.
public struct StabilizationPlanner: Sendable {

  /// Creates a stateless stabilization-plan builder.
  public init() {}

  /// Builds a plan for the source observation times.
  public func makePlan(
    from analysis: StabilizationAnalysis,
    settings: StabilizationSettings = .standard
  ) throws -> StabilizationPlan {
    try makePlan(
      from: analysis,
      settings: settings,
      renderTimes: analysis.observations.map(\.presentationTime)
    )
  }

  /// Builds a plan whose segment-constant crop covers every supplied render time.
  ///
  /// A custom compositor that requests a cadence different from the analyzed
  /// samples must pass those times here. This makes the coverage contract
  /// explicit instead of assuming that analysis and rendering use one cadence;
  /// its sampling guarantee is limited to the configured safety-inset footprint.
  public func makePlan(
    from analysis: StabilizationAnalysis,
    settings: StabilizationSettings = .standard,
    renderTimes: [CMTime]
  ) throws -> StabilizationPlan {
    for renderTime in renderTimes where renderTime.isNumeric == false {
      throw StabilizationError.invalidPresentationTime(renderTime)
    }
    for renderTime in renderTimes where analysis.timeRange.containsTime(renderTime) == false {
      throw StabilizationError.requestedTimeOutsideTimeRange(
        presentationTime: renderTime,
        timeRange: analysis.timeRange
      )
    }

    let outputBounds = Self.isotropicSourceBounds(
      displaySize: analysis.sourceDisplaySize
    )
    let safeSourceBounds: CGRect
    if settings.strength == 0 {
      // Strength zero is a true spatial bypass. The renderer samples the source
      // at its original pixel centers, so stabilization must not introduce the
      // safety crop that is only needed around an authored correction.
      safeSourceBounds = outputBounds
    } else {
      let longerDimension = max(
        analysis.sourceDisplaySize.width,
        analysis.sourceDisplaySize.height
      )
      let normalizedSafetyInset =
        CGFloat(settings.samplingSafetyInsetPixels) / longerDimension
      safeSourceBounds = outputBounds.insetBy(
        dx: normalizedSafetyInset,
        dy: normalizedSafetyInset
      )
      guard safeSourceBounds.width > 0, safeSourceBounds.height > 0 else {
        throw StabilizationError.cropLimitExceeded(
          presentationTime: analysis.observations[0].presentationTime,
          maximumScale: settings.maximumAutomaticScale
        )
      }
    }
    let pathSegmentRanges = Self.pathSegmentRanges(in: analysis.observations)
    var keyframes: [StabilizationPlanKeyframe] = []
    keyframes.reserveCapacity(analysis.observations.count)

    for (pathSegmentIndex, range) in pathSegmentRanges.enumerated() {
      let observations = Array(analysis.observations[range])
      let cameraPaths = try Self.accumulatedCameraPaths(observations)
      let smoothedPaths = try Self.smoothedCameraPaths(
        cameraPaths,
        observations: observations,
        radius: settings.smoothingRadius
      )

      for index in observations.indices {
        let correction: StabilizationSimilarityTransform
        if settings.strength == 0 {
          correction = .identity
        } else {
          let desiredPath = try cameraPaths[index].interpolated(
            to: smoothedPaths[index],
            progress: settings.strength
          )
          correction = try cameraPaths[index]
            .inverted()
            .followed(by: desiredPath)
        }
        keyframes.append(
          StabilizationPlanKeyframe(
            presentationTime: observations[index].presentationTime,
            unzoomedTransform: correction,
            cropScale: 1,
            confidence: observations[index].confidence,
            pathSegmentIndex: pathSegmentIndex
          )
        )
      }
    }

    let evaluationTimes = (renderTimes + analysis.observations.map(\.presentationTime))
      .sorted()
      .reduce(into: [CMTime]()) { result, time in
        if result.last != time {
          result.append(time)
        }
      }
    let croppedKeyframes = try Self.applyingPathSegmentCrop(
      to: keyframes,
      evaluationTimes: evaluationTimes,
      outputBounds: outputBounds,
      safeSourceBounds: safeSourceBounds,
      maximumScale: settings.maximumAutomaticScale
    )
    return try StabilizationPlan(
      sourceDisplaySize: analysis.sourceDisplaySize,
      timeRange: analysis.timeRange,
      settings: settings,
      keyframes: croppedKeyframes,
      outputBounds: outputBounds,
      safeSourceBounds: safeSourceBounds
    )
  }

  private static func pathSegmentRanges(
    in observations: [StabilizationMotionObservation]
  ) -> [Range<Int>] {
    var starts = [0]
    for index in observations.indices.dropFirst()
    where observations[index].startsNewPathSegment {
      starts.append(index)
    }
    let ends = Array(starts.dropFirst()) + [observations.count]
    return zip(starts, ends).map { start, end in
      start..<end
    }
  }

  private static func accumulatedCameraPaths(
    _ observations: [StabilizationMotionObservation]
  ) throws -> [StabilizationSimilarityTransform] {
    var path = StabilizationSimilarityTransform.identity
    return try observations.enumerated().map { index, observation in
      if index == 0 || observation.startsNewPathSegment {
        path = .identity
      } else {
        path = try path.followed(by: observation.referenceToCurrentTransform)
      }
      return path
    }
  }

  private static func smoothedCameraPaths(
    _ paths: [StabilizationSimilarityTransform],
    observations: [StabilizationMotionObservation],
    radius: TimeInterval
  ) throws -> [StabilizationSimilarityTransform] {
    guard paths.count > 1, radius > 0 else { return paths }
    let timedPaths = zip(paths, observations)
      .map { path, observation in
        TimedCameraPath(
          presentationTime: observation.presentationTime,
          confidenceWeight: max(observation.confidence, 0.05),
          components: CameraPathComponents(path)
        )
      }
      .sorted { $0.presentationTime < $1.presentationTime }
    let originTime = timedPaths[0].presentationTime
    let times = timedPaths.map {
      ($0.presentationTime - originTime).seconds
    }
    let confidenceWeights = timedPaths.map(\.confidenceWeight)
    let components = timedPaths.map(\.components)
    var lowerWindowIndex = 0
    var upperWindowIndex = 0
    var smoothedPaths: [StabilizationSimilarityTransform] = []
    smoothedPaths.reserveCapacity(paths.count)

    for targetIndex in timedPaths.indices {
      let targetTime = times[targetIndex]
      while lowerWindowIndex < times.count,
        targetTime - times[lowerWindowIndex] >= radius
      {
        lowerWindowIndex += 1
      }
      upperWindowIndex = max(upperWindowIndex, lowerWindowIndex)
      while upperWindowIndex < times.count,
        times[upperWindowIndex] - targetTime < radius
      {
        upperWindowIndex += 1
      }

      let smoothed = localLinearComponents(
        values: components,
        times: times,
        confidenceWeights: confidenceWeights,
        targetIndex: targetIndex,
        window: lowerWindowIndex..<upperWindowIndex,
        radius: radius
      )
      smoothedPaths.append(try smoothed.similarityTransform())
    }
    return smoothedPaths
  }

  /// Zero-phase local-linear regression preserves a constant-velocity pan,
  /// rotation, or zoom while suppressing higher-frequency handheld jitter.
  /// The shared temporal weights are accumulated once for all four similarity
  /// channels, and the monotonic window keeps work proportional to the samples
  /// inside `radius` instead of the complete scene length.
  private static func localLinearComponents(
    values: [CameraPathComponents],
    times: [Double],
    confidenceWeights: [Double],
    targetIndex: Int,
    window: Range<Int>,
    radius: TimeInterval
  ) -> CameraPathComponents {
    let targetTime = times[targetIndex]
    var weightSum = 0.0
    var weightedTime = 0.0
    var weightedTimeSquared = 0.0
    var weightedValue = CameraPathComponents.zero
    var weightedTimeValue = CameraPathComponents.zero

    for index in window {
      let relativeTime = times[index] - targetTime
      let normalizedDistance = abs(relativeTime) / radius
      guard normalizedDistance < 1 else { continue }
      let distanceCubed = normalizedDistance * normalizedDistance * normalizedDistance
      let kernelBase = 1 - distanceCubed
      let kernel = kernelBase * kernelBase * kernelBase
      let weight = kernel * confidenceWeights[index]
      weightSum += weight
      weightedTime += weight * relativeTime
      weightedTimeSquared += weight * relativeTime * relativeTime
      weightedValue.add(values[index], multipliedBy: weight)
      weightedTimeValue.add(
        values[index],
        multipliedBy: weight * relativeTime
      )
    }

    guard weightSum > .ulpOfOne else { return values[targetIndex] }
    let determinant =
      weightSum * weightedTimeSquared
      - weightedTime * weightedTime
    guard abs(determinant) > .ulpOfOne else {
      return weightedValue.scaled(by: 1 / weightSum)
    }
    return
      weightedValue
      .scaled(by: weightedTimeSquared / determinant)
      .adding(
        weightedTimeValue.scaled(by: -weightedTime / determinant)
      )
  }

  private static func applyingPathSegmentCrop(
    to keyframes: [StabilizationPlanKeyframe],
    evaluationTimes: [CMTime],
    outputBounds: CGRect,
    safeSourceBounds: CGRect,
    maximumScale: Double
  ) throws -> [StabilizationPlanKeyframe] {
    var croppedKeyframes: [StabilizationPlanKeyframe] = []
    croppedKeyframes.reserveCapacity(keyframes.count)
    var pathSegmentStartIndex = 0
    var evaluationTimeIndex = 0

    while pathSegmentStartIndex < keyframes.count {
      let pathSegmentIndex = keyframes[pathSegmentStartIndex].pathSegmentIndex
      var pathSegmentEndIndex = pathSegmentStartIndex + 1
      while pathSegmentEndIndex < keyframes.count,
        keyframes[pathSegmentEndIndex].pathSegmentIndex == pathSegmentIndex
      {
        pathSegmentEndIndex += 1
      }
      let pathSegmentKeyframes = Array(
        keyframes[pathSegmentStartIndex..<pathSegmentEndIndex]
      )
      guard
        let first = pathSegmentKeyframes.first,
        let last = pathSegmentKeyframes.last
      else {
        pathSegmentStartIndex = pathSegmentEndIndex
        continue
      }

      while evaluationTimeIndex < evaluationTimes.count,
        evaluationTimes[evaluationTimeIndex] < first.presentationTime
      {
        evaluationTimeIndex += 1
      }
      var pathSegmentTimes: [CMTime] = []
      var pathSegmentEvaluationTimeIndex = evaluationTimeIndex
      while pathSegmentEvaluationTimeIndex < evaluationTimes.count,
        evaluationTimes[pathSegmentEvaluationTimeIndex] <= last.presentationTime
      {
        pathSegmentTimes.append(evaluationTimes[pathSegmentEvaluationTimeIndex])
        pathSegmentEvaluationTimeIndex += 1
      }
      let times =
        pathSegmentTimes.isEmpty
        ? pathSegmentKeyframes.map(\.presentationTime)
        : pathSegmentTimes
      evaluationTimeIndex = pathSegmentEvaluationTimeIndex
      var reciprocalScaleRange = (1 / maximumScale)...1.0
      var lowerKeyframeIndex = 0

      for time in times {
        let keyframe = try interpolatedKeyframe(
          at: time,
          within: pathSegmentKeyframes,
          lowerKeyframeIndex: &lowerKeyframeIndex
        )
        guard
          let feasibleRange = try StabilizationCropPlanner.feasibleReciprocalScaleRange(
            for: keyframe.unzoomedTransform,
            outputBounds: outputBounds,
            safeSourceBounds: safeSourceBounds,
            maximumScale: maximumScale
          ),
          let intersection = reciprocalScaleRange.intersection(feasibleRange)
        else {
          throw StabilizationError.cropLimitExceeded(
            presentationTime: time,
            maximumScale: maximumScale
          )
        }
        reciprocalScaleRange = intersection
      }
      let pathSegmentScale = 1 / reciprocalScaleRange.upperBound
      croppedKeyframes.append(
        contentsOf: pathSegmentKeyframes.map { keyframe in
          StabilizationPlanKeyframe(
            presentationTime: keyframe.presentationTime,
            unzoomedTransform: keyframe.unzoomedTransform,
            cropScale: pathSegmentScale,
            confidence: keyframe.confidence,
            pathSegmentIndex: keyframe.pathSegmentIndex
          )
        }
      )
      pathSegmentStartIndex = pathSegmentEndIndex
    }
    return croppedKeyframes
  }

  private static func interpolatedKeyframe(
    at presentationTime: CMTime,
    within keyframes: [StabilizationPlanKeyframe],
    lowerKeyframeIndex: inout Int
  ) throws -> StabilizationPlanKeyframe {
    guard let first = keyframes.first, let last = keyframes.last else {
      throw StabilizationError.missingObservations
    }
    if presentationTime <= first.presentationTime {
      lowerKeyframeIndex = 0
      return first
    }
    while lowerKeyframeIndex + 1 < keyframes.count,
      keyframes[lowerKeyframeIndex + 1].presentationTime <= presentationTime
    {
      lowerKeyframeIndex += 1
    }
    if lowerKeyframeIndex == keyframes.count - 1
      || presentationTime >= last.presentationTime
    {
      return last
    }
    let upperIndex = lowerKeyframeIndex + 1
    let lower = keyframes[lowerKeyframeIndex]
    let upper = keyframes[upperIndex]
    if presentationTime == lower.presentationTime { return lower }
    let progress =
      (presentationTime - lower.presentationTime).seconds
      / (upper.presentationTime - lower.presentationTime).seconds
    return StabilizationPlanKeyframe(
      presentationTime: presentationTime,
      unzoomedTransform: try lower.unzoomedTransform.interpolated(
        to: upper.unzoomedTransform,
        progress: progress
      ),
      cropScale: 1,
      confidence:
        lower.confidence * (1 - progress)
        + upper.confidence * progress,
      pathSegmentIndex: lower.pathSegmentIndex
    )
  }

  private static func isotropicSourceBounds(displaySize: CGSize) -> CGRect {
    let longerDimension = max(displaySize.width, displaySize.height)
    let width = displaySize.width / longerDimension
    let height = displaySize.height / longerDimension
    return CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
  }
}

private struct TimedCameraPath {
  let presentationTime: CMTime
  let confidenceWeight: Double
  let components: CameraPathComponents
}

/// Scalar representation used to smooth every similarity channel with one set
/// of temporal regression weights.
private struct CameraPathComponents {
  static let zero = CameraPathComponents(
    translationX: 0,
    translationY: 0,
    rotationRadians: 0,
    logScale: 0
  )

  var translationX: Double
  var translationY: Double
  var rotationRadians: Double
  var logScale: Double

  init(_ transform: StabilizationSimilarityTransform) {
    self.init(
      translationX: Double(transform.translation.x),
      translationY: Double(transform.translation.y),
      rotationRadians: transform.rotationRadians,
      logScale: log(transform.scale)
    )
  }

  init(
    translationX: Double,
    translationY: Double,
    rotationRadians: Double,
    logScale: Double
  ) {
    self.translationX = translationX
    self.translationY = translationY
    self.rotationRadians = rotationRadians
    self.logScale = logScale
  }

  mutating func add(
    _ other: CameraPathComponents,
    multipliedBy multiplier: Double
  ) {
    translationX += other.translationX * multiplier
    translationY += other.translationY * multiplier
    rotationRadians += other.rotationRadians * multiplier
    logScale += other.logScale * multiplier
  }

  func scaled(by multiplier: Double) -> CameraPathComponents {
    CameraPathComponents(
      translationX: translationX * multiplier,
      translationY: translationY * multiplier,
      rotationRadians: rotationRadians * multiplier,
      logScale: logScale * multiplier
    )
  }

  func adding(_ other: CameraPathComponents) -> CameraPathComponents {
    CameraPathComponents(
      translationX: translationX + other.translationX,
      translationY: translationY + other.translationY,
      rotationRadians: rotationRadians + other.rotationRadians,
      logScale: logScale + other.logScale
    )
  }

  func similarityTransform() throws -> StabilizationSimilarityTransform {
    try StabilizationSimilarityTransform(
      translation: CGPoint(x: translationX, y: translationY),
      rotationRadians: rotationRadians,
      scale: exp(logScale)
    )
  }
}

enum StabilizationCropPlanner {

  /// Convenience for exact geometric containment with no sampling inset.
  static func feasibleReciprocalScaleRange(
    for transform: StabilizationSimilarityTransform,
    sourceBounds: CGRect,
    maximumScale: Double
  ) throws -> ClosedRange<Double>? {
    try feasibleReciprocalScaleRange(
      for: transform,
      outputBounds: sourceBounds,
      safeSourceBounds: sourceBounds,
      maximumScale: maximumScale
    )
  }

  static func feasibleReciprocalScaleRange(
    for transform: StabilizationSimilarityTransform,
    outputBounds: CGRect,
    safeSourceBounds: CGRect,
    maximumScale: Double
  ) throws -> ClosedRange<Double>? {
    guard
      maximumScale.isFinite,
      maximumScale >= 1,
      isValid(bounds: outputBounds),
      isValid(bounds: safeSourceBounds)
    else {
      return nil
    }
    let inverse = try transform.inverted()
    var feasibleRange = (1 / maximumScale)...1.0
    let corners = [
      CGPoint(x: outputBounds.minX, y: outputBounds.minY),
      CGPoint(x: outputBounds.maxX, y: outputBounds.minY),
      CGPoint(x: outputBounds.minX, y: outputBounds.maxY),
      CGPoint(x: outputBounds.maxX, y: outputBounds.maxY),
    ]

    for corner in corners {
      let linearCorner = inverseLinearPart(of: inverse, appliedTo: corner)
      guard
        let xRange = feasibleRangeForLinearCoordinate(
          coefficient: Double(linearCorner.x),
          constant: Double(inverse.translation.x),
          bounds: safeSourceBounds.minX...safeSourceBounds.maxX
        ),
        let yRange = feasibleRangeForLinearCoordinate(
          coefficient: Double(linearCorner.y),
          constant: Double(inverse.translation.y),
          bounds: safeSourceBounds.minY...safeSourceBounds.maxY
        ),
        let xyIntersection = xRange.intersection(yRange),
        let completeIntersection = feasibleRange.intersection(xyIntersection)
      else {
        return nil
      }
      feasibleRange = completeIntersection
    }
    return feasibleRange
  }

  static func isScale(
    _ scale: Double,
    validFor transform: StabilizationSimilarityTransform,
    sourceBounds: CGRect
  ) -> Bool {
    isScale(
      scale,
      validFor: transform,
      outputBounds: sourceBounds,
      safeSourceBounds: sourceBounds
    )
  }

  static func isScale(
    _ scale: Double,
    validFor transform: StabilizationSimilarityTransform,
    outputBounds: CGRect,
    safeSourceBounds: CGRect
  ) -> Bool {
    guard scale.isFinite, scale >= 1 else { return false }
    guard
      let range = try? feasibleReciprocalScaleRange(
        for: transform,
        outputBounds: outputBounds,
        safeSourceBounds: safeSourceBounds,
        maximumScale: scale
      )
    else {
      return false
    }
    let reciprocalScale = 1 / scale
    let tolerance = 1e-10
    return
      reciprocalScale >= range.lowerBound - tolerance
      && reciprocalScale <= range.upperBound + tolerance
  }

  private static func isValid(bounds: CGRect) -> Bool {
    bounds.width > 0
      && bounds.height > 0
      && bounds.minX.isFinite
      && bounds.minY.isFinite
      && bounds.maxX.isFinite
      && bounds.maxY.isFinite
  }

  private static func inverseLinearPart(
    of transform: StabilizationSimilarityTransform,
    appliedTo point: CGPoint
  ) -> CGPoint {
    let translated = transform.applying(to: point)
    return CGPoint(
      x: translated.x - transform.translation.x,
      y: translated.y - transform.translation.y
    )
  }

  private static func feasibleRangeForLinearCoordinate(
    coefficient: Double,
    constant: Double,
    bounds: ClosedRange<CGFloat>
  ) -> ClosedRange<Double>? {
    let lowerBound = Double(bounds.lowerBound)
    let upperBound = Double(bounds.upperBound)
    if abs(coefficient) <= .ulpOfOne {
      guard constant >= lowerBound, constant <= upperBound else { return nil }
      return (-Double.infinity)...Double.infinity
    }
    let first = (lowerBound - constant) / coefficient
    let second = (upperBound - constant) / coefficient
    return min(first, second)...max(first, second)
  }
}

extension ClosedRange where Bound == Double {
  fileprivate func intersection(
    _ other: ClosedRange<Double>
  ) -> ClosedRange<Double>? {
    let lowerBound = Swift.max(lowerBound, other.lowerBound)
    let upperBound = Swift.min(upperBound, other.upperBound)
    guard lowerBound <= upperBound else { return nil }
    return lowerBound...upperBound
  }
}
