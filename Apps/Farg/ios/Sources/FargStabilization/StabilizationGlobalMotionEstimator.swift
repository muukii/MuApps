//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreMedia
import Foundation

/// One directed point match used to estimate reference-to-current camera motion.
///
/// Both points use centered isotropic display coordinates. `weight` lets a
/// future hardware analyzer reduce the influence of unreliable or masked
/// regions without changing the robust-fitting algorithm.
struct StabilizationPointCorrespondence: Equatable, Sendable {
  let referencePoint: CGPoint
  let currentPoint: CGPoint
  let weight: Double

  init(
    referencePoint: CGPoint,
    currentPoint: CGPoint,
    weight: Double = 1
  ) {
    self.referencePoint = referencePoint
    self.currentPoint = currentPoint
    self.weight = weight
  }

  var isValid: Bool {
    referencePoint.x.isFinite
      && referencePoint.y.isFinite
      && currentPoint.x.isFinite
      && currentPoint.y.isFinite
      && weight.isFinite
      && weight > 0
  }
}

/// Tuning values for deterministic global-similarity RANSAC.
struct StabilizationGlobalMotionPolicy: Equatable, Sendable {
  var minimumCorrespondenceCount = 8
  var maximumCorrespondenceCount = 2_048
  var maximumCandidateCount = 192
  var minimumPairBaseline = 0.025
  var inlierThreshold = 0.0075
  var minimumInlierRatio = 0.35

  /// Number of image quadrants that must independently support a camera model.
  var minimumSupportedQuadrantCount = 3

  /// Minimum number of inliers required before one quadrant counts as support.
  var minimumInliersPerSupportedQuadrant = 2

  /// Minimum fraction of a quadrant's weight that must agree with the model.
  var minimumQuadrantInlierRatio = 0.25

  /// Minimum mean inlier ratio after giving every image quadrant equal weight.
  var minimumBalancedInlierRatio = 0.5

  /// Largest support deficit that still makes a distinct model ambiguous.
  var maximumCompetingSupportGap = 0.1

  /// Minimum output displacement that makes two fitted models distinct.
  var minimumCompetingModelSeparation = 0.015
}

/// Diagnostics retained for path segmentation but not for long-lived analysis.
struct StabilizationGlobalMotionFit: Equatable, Sendable {
  let transform: StabilizationSimilarityTransform
  let confidence: Double
  let inlierCount: Int
  let correspondenceCount: Int
  let rootMeanSquareResidual: Double
}

/// Fits one global camera transform while rejecting independently moving regions.
struct StabilizationGlobalMotionEstimator: Sendable {

  var policy = StabilizationGlobalMotionPolicy()

  func estimate(
    correspondences input: [StabilizationPointCorrespondence]
  ) throws -> StabilizationGlobalMotionFit {
    let validCorrespondences = input.filter(\.isValid).sorted {
      if $0.referencePoint.x != $1.referencePoint.x {
        return $0.referencePoint.x < $1.referencePoint.x
      }
      if $0.referencePoint.y != $1.referencePoint.y {
        return $0.referencePoint.y < $1.referencePoint.y
      }
      if $0.currentPoint.x != $1.currentPoint.x {
        return $0.currentPoint.x < $1.currentPoint.x
      }
      if $0.currentPoint.y != $1.currentPoint.y {
        return $0.currentPoint.y < $1.currentPoint.y
      }
      return $0.weight < $1.weight
    }
    guard validCorrespondences.count >= policy.minimumCorrespondenceCount else {
      throw StabilizationError.insufficientCorrespondences(
        validCorrespondences.count
      )
    }

    let correspondences = uniformlySampled(validCorrespondences)
    let totalWeight = correspondences.reduce(0) { $0 + $1.weight }
    let quadrantTotalWeights = totalWeightsByQuadrant(correspondences)
    var generator = DeterministicGenerator(
      state: UInt64(truncatingIfNeeded: correspondences.count)
        ^ 0xD1B5_4A32_D192_ED03
    )
    var candidates: [Candidate] = []
    candidates.reserveCapacity(policy.maximumCandidateCount)

    for _ in 0..<policy.maximumCandidateCount {
      let firstIndex = generator.index(upperBound: correspondences.count)
      var secondIndex = generator.index(upperBound: correspondences.count - 1)
      if secondIndex >= firstIndex {
        secondIndex += 1
      }
      guard
        let transform = try candidateTransform(
          first: correspondences[firstIndex],
          second: correspondences[secondIndex]
        )
      else {
        continue
      }

      let evaluated = evaluate(
        transform: transform,
        correspondences: correspondences,
        totalWeight: totalWeight,
        quadrantTotalWeights: quadrantTotalWeights
      )
      candidates.append(evaluated)
    }

    var refinedCandidates: [Candidate] = []
    refinedCandidates.reserveCapacity(candidates.count)
    for candidate in candidates {
      let inliers = zip(correspondences, candidate.inlierMask)
        .compactMap { correspondence, isInlier in
          isInlier ? correspondence : nil
        }
      guard
        let refinedTransform = try? leastSquaresTransform(inliers)
      else {
        continue
      }
      let refined = evaluate(
        transform: refinedTransform,
        correspondences: correspondences,
        totalWeight: totalWeight,
        quadrantTotalWeights: quadrantTotalWeights
      )
      if isAcceptable(refined) {
        refinedCandidates.append(refined)
      }
    }

    var bestCandidate: Candidate?
    for candidate in refinedCandidates where candidate.isPreferred(over: bestCandidate) {
      bestCandidate = candidate
    }
    guard let bestCandidate else {
      throw StabilizationError.cannotFitGlobalMotion
    }

    let hasAmbiguousCompetitor = refinedCandidates.contains { candidate in
      guard
        modelSeparation(
          between: bestCandidate.transform,
          and: candidate.transform,
          over: correspondences
        ) >= policy.minimumCompetingModelSeparation
      else {
        return false
      }

      return candidate.inlierRatio + policy.maximumCompetingSupportGap
        >= bestCandidate.inlierRatio
        && candidate.balancedInlierRatio + policy.maximumCompetingSupportGap
          >= bestCandidate.balancedInlierRatio
    }
    guard hasAmbiguousCompetitor == false else {
      throw StabilizationError.cannotFitGlobalMotion
    }

    let residualQuality = max(
      0,
      1 - bestCandidate.rootMeanSquareResidual / policy.inlierThreshold
    )
    let confidence = min(
      max(bestCandidate.inlierRatio * residualQuality, 0),
      1
    )
    return StabilizationGlobalMotionFit(
      transform: bestCandidate.transform,
      confidence: confidence,
      inlierCount: bestCandidate.inlierMask.count(where: { $0 }),
      correspondenceCount: correspondences.count,
      rootMeanSquareResidual: bestCandidate.rootMeanSquareResidual
    )
  }

  private func uniformlySampled(
    _ correspondences: [StabilizationPointCorrespondence]
  ) -> [StabilizationPointCorrespondence] {
    guard correspondences.count > policy.maximumCorrespondenceCount else {
      return correspondences
    }
    let stride = Double(correspondences.count) / Double(policy.maximumCorrespondenceCount)
    return (0..<policy.maximumCorrespondenceCount).map { index in
      correspondences[min(Int(Double(index) * stride), correspondences.count - 1)]
    }
  }

  private func candidateTransform(
    first: StabilizationPointCorrespondence,
    second: StabilizationPointCorrespondence
  ) throws -> StabilizationSimilarityTransform? {
    let referenceDelta = CGPoint(
      x: second.referencePoint.x - first.referencePoint.x,
      y: second.referencePoint.y - first.referencePoint.y
    )
    let currentDelta = CGPoint(
      x: second.currentPoint.x - first.currentPoint.x,
      y: second.currentPoint.y - first.currentPoint.y
    )
    let denominator =
      referenceDelta.x * referenceDelta.x
      + referenceDelta.y * referenceDelta.y
    guard denominator >= policy.minimumPairBaseline * policy.minimumPairBaseline else {
      return nil
    }

    let real =
      (referenceDelta.x * currentDelta.x
        + referenceDelta.y * currentDelta.y) / denominator
    let imaginary =
      (referenceDelta.x * currentDelta.y
        - referenceDelta.y * currentDelta.x) / denominator
    let scale = hypot(real, imaginary)
    guard scale.isFinite, scale > 0 else { return nil }
    let rotation = atan2(imaginary, real)
    let linearFirst = CGPoint(
      x: real * first.referencePoint.x - imaginary * first.referencePoint.y,
      y: imaginary * first.referencePoint.x + real * first.referencePoint.y
    )
    return try StabilizationSimilarityTransform(
      translation: CGPoint(
        x: first.currentPoint.x - linearFirst.x,
        y: first.currentPoint.y - linearFirst.y
      ),
      rotationRadians: rotation,
      scale: scale
    )
  }

  private func leastSquaresTransform(
    _ correspondences: [StabilizationPointCorrespondence]
  ) throws -> StabilizationSimilarityTransform {
    guard correspondences.count >= 2 else {
      throw StabilizationError.cannotFitGlobalMotion
    }
    let totalWeight = correspondences.reduce(0) { $0 + $1.weight }
    guard totalWeight.isFinite, totalWeight > 0 else {
      throw StabilizationError.cannotFitGlobalMotion
    }

    let referenceCentroid = correspondences.reduce(CGPoint.zero) { result, item in
      CGPoint(
        x: result.x + item.referencePoint.x * item.weight,
        y: result.y + item.referencePoint.y * item.weight
      )
    }
    let currentCentroid = correspondences.reduce(CGPoint.zero) { result, item in
      CGPoint(
        x: result.x + item.currentPoint.x * item.weight,
        y: result.y + item.currentPoint.y * item.weight
      )
    }
    let referenceMean = CGPoint(
      x: referenceCentroid.x / totalWeight,
      y: referenceCentroid.y / totalWeight
    )
    let currentMean = CGPoint(
      x: currentCentroid.x / totalWeight,
      y: currentCentroid.y / totalWeight
    )

    var denominator = 0.0
    var realNumerator = 0.0
    var imaginaryNumerator = 0.0
    for item in correspondences {
      let referenceX = item.referencePoint.x - referenceMean.x
      let referenceY = item.referencePoint.y - referenceMean.y
      let currentX = item.currentPoint.x - currentMean.x
      let currentY = item.currentPoint.y - currentMean.y
      denominator += item.weight * (referenceX * referenceX + referenceY * referenceY)
      realNumerator += item.weight * (referenceX * currentX + referenceY * currentY)
      imaginaryNumerator += item.weight * (referenceX * currentY - referenceY * currentX)
    }
    guard denominator.isFinite, denominator > .ulpOfOne else {
      throw StabilizationError.cannotFitGlobalMotion
    }

    let real = realNumerator / denominator
    let imaginary = imaginaryNumerator / denominator
    let scale = hypot(real, imaginary)
    guard scale.isFinite, scale > 0 else {
      throw StabilizationError.cannotFitGlobalMotion
    }
    let linearMean = CGPoint(
      x: real * referenceMean.x - imaginary * referenceMean.y,
      y: imaginary * referenceMean.x + real * referenceMean.y
    )
    return try StabilizationSimilarityTransform(
      translation: CGPoint(
        x: currentMean.x - linearMean.x,
        y: currentMean.y - linearMean.y
      ),
      rotationRadians: atan2(imaginary, real),
      scale: scale
    )
  }

  private func evaluate(
    transform: StabilizationSimilarityTransform,
    correspondences: [StabilizationPointCorrespondence],
    totalWeight: Double,
    quadrantTotalWeights: [Double]
  ) -> Candidate {
    var inlierMask: [Bool] = []
    inlierMask.reserveCapacity(correspondences.count)
    var inlierWeight = 0.0
    var weightedSquaredResidual = 0.0
    var quadrantInlierCounts = Array(repeating: 0, count: 4)
    var quadrantInlierWeights = Array(repeating: 0.0, count: 4)

    for correspondence in correspondences {
      let predicted = transform.applying(to: correspondence.referencePoint)
      let residual = hypot(
        predicted.x - correspondence.currentPoint.x,
        predicted.y - correspondence.currentPoint.y
      )
      let isInlier = residual <= policy.inlierThreshold
      inlierMask.append(isInlier)
      if isInlier {
        inlierWeight += correspondence.weight
        weightedSquaredResidual += correspondence.weight * residual * residual
        let quadrantIndex = quadrantIndex(for: correspondence.referencePoint)
        quadrantInlierCounts[quadrantIndex] += 1
        quadrantInlierWeights[quadrantIndex] += correspondence.weight
      }
    }
    let quadrantInlierRatios = zip(
      quadrantInlierWeights,
      quadrantTotalWeights
    ).map { inlierWeight, quadrantTotalWeight in
      quadrantTotalWeight > 0 ? inlierWeight / quadrantTotalWeight : 0
    }
    let supportedQuadrantCount = zip(
      quadrantInlierCounts,
      quadrantInlierRatios
    ).count { inlierCount, inlierRatio in
      inlierCount >= policy.minimumInliersPerSupportedQuadrant
        && inlierRatio >= policy.minimumQuadrantInlierRatio
    }
    let balancedInlierRatio =
      quadrantInlierRatios.reduce(0, +) / Double(quadrantInlierRatios.count)
    let rootMeanSquareResidual =
      inlierWeight > 0
      ? sqrt(weightedSquaredResidual / inlierWeight)
      : .infinity
    return Candidate(
      transform: transform,
      inlierMask: inlierMask,
      inlierWeight: inlierWeight,
      inlierRatio: inlierWeight / totalWeight,
      supportedQuadrantCount: supportedQuadrantCount,
      balancedInlierRatio: balancedInlierRatio,
      rootMeanSquareResidual: rootMeanSquareResidual
    )
  }

  private func isAcceptable(_ candidate: Candidate) -> Bool {
    candidate.inlierRatio >= policy.minimumInlierRatio
      && candidate.supportedQuadrantCount >= policy.minimumSupportedQuadrantCount
      && candidate.balancedInlierRatio >= policy.minimumBalancedInlierRatio
  }

  private func totalWeightsByQuadrant(
    _ correspondences: [StabilizationPointCorrespondence]
  ) -> [Double] {
    var weights = Array(repeating: 0.0, count: 4)
    for correspondence in correspondences {
      weights[quadrantIndex(for: correspondence.referencePoint)] += correspondence.weight
    }
    return weights
  }

  private func quadrantIndex(for point: CGPoint) -> Int {
    let horizontalOffset = point.x < 0 ? 0 : 1
    let verticalOffset = point.y < 0 ? 0 : 2
    return horizontalOffset + verticalOffset
  }

  private func modelSeparation(
    between first: StabilizationSimilarityTransform,
    and second: StabilizationSimilarityTransform,
    over correspondences: [StabilizationPointCorrespondence]
  ) -> Double {
    guard let firstCorrespondence = correspondences.first else { return 0 }
    var minimumX = firstCorrespondence.referencePoint.x
    var maximumX = firstCorrespondence.referencePoint.x
    var minimumY = firstCorrespondence.referencePoint.y
    var maximumY = firstCorrespondence.referencePoint.y
    for correspondence in correspondences.dropFirst() {
      minimumX = min(minimumX, correspondence.referencePoint.x)
      maximumX = max(maximumX, correspondence.referencePoint.x)
      minimumY = min(minimumY, correspondence.referencePoint.y)
      maximumY = max(maximumY, correspondence.referencePoint.y)
    }
    let center = CGPoint(
      x: (minimumX + maximumX) / 2,
      y: (minimumY + maximumY) / 2
    )
    let anchors = [
      center,
      CGPoint(x: minimumX, y: minimumY),
      CGPoint(x: maximumX, y: minimumY),
      CGPoint(x: minimumX, y: maximumY),
      CGPoint(x: maximumX, y: maximumY),
    ]
    return anchors.reduce(0) { separation, point in
      let firstPrediction = first.applying(to: point)
      let secondPrediction = second.applying(to: point)
      return max(
        separation,
        hypot(
          firstPrediction.x - secondPrediction.x,
          firstPrediction.y - secondPrediction.y
        )
      )
    }
  }
}

/// Converts robust fit confidence into explicit camera-path resets.
struct StabilizationObservationEstimator: Sendable {

  var globalMotionEstimator = StabilizationGlobalMotionEstimator()
  var minimumContinuousConfidence = 0.2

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

  func makeObservation(
    referenceTime: CMTime,
    presentationTime: CMTime,
    correspondences: [StabilizationPointCorrespondence]
  ) throws -> StabilizationMotionObservation {
    let fit: StabilizationGlobalMotionFit
    do {
      fit = try globalMotionEstimator.estimate(
        correspondences: correspondences
      )
    } catch let error as StabilizationError {
      switch error {
      case .insufficientCorrespondences, .cannotFitGlobalMotion:
        return try pathSegmentStart(
          referenceTime: referenceTime,
          presentationTime: presentationTime
        )
      default:
        throw error
      }
    }
    guard fit.confidence >= minimumContinuousConfidence else {
      return try pathSegmentStart(
        referenceTime: referenceTime,
        presentationTime: presentationTime
      )
    }
    return try StabilizationMotionObservation(
      referenceTime: referenceTime,
      presentationTime: presentationTime,
      referenceToCurrentTransform: fit.transform,
      confidence: fit.confidence
    )
  }

  private func pathSegmentStart(
    referenceTime: CMTime,
    presentationTime: CMTime
  ) throws -> StabilizationMotionObservation {
    try StabilizationMotionObservation(
      referenceTime: referenceTime,
      presentationTime: presentationTime,
      referenceToCurrentTransform: .identity,
      confidence: 0,
      pathBoundaryReason: .trackingLoss
    )
  }
}

private struct Candidate {
  let transform: StabilizationSimilarityTransform
  let inlierMask: [Bool]
  let inlierWeight: Double
  let inlierRatio: Double
  let supportedQuadrantCount: Int
  let balancedInlierRatio: Double
  let rootMeanSquareResidual: Double

  func isPreferred(over other: Candidate?) -> Bool {
    guard let other else { return true }
    if supportedQuadrantCount != other.supportedQuadrantCount {
      return supportedQuadrantCount > other.supportedQuadrantCount
    }
    if balancedInlierRatio != other.balancedInlierRatio {
      return balancedInlierRatio > other.balancedInlierRatio
    }
    if inlierWeight != other.inlierWeight {
      return inlierWeight > other.inlierWeight
    }
    return rootMeanSquareResidual < other.rootMeanSquareResidual
  }
}

private struct DeterministicGenerator {
  var state: UInt64

  mutating func index(upperBound: Int) -> Int {
    // SplitMix64 avoids the repeating low-bit pattern that a raw LCG modulo an
    // even correspondence count would otherwise feed into RANSAC sampling.
    state &+= 0x9E37_79B9_7F4A_7C15
    var value = state
    value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
    value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
    value ^= value >> 31
    return Int(value % UInt64(upperBound))
  }
}
