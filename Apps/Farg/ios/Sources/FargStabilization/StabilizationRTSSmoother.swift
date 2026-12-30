//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation

/// One confidence-rated scalar observation on a presentation-time path.
///
/// The numeric core deliberately has no dependency on Core Media,
/// VideoToolbox, camera transforms, or crop geometry. Callers convert authored
/// timestamps to relative seconds before constructing samples.
struct StabilizationRTSSample: Equatable, Sendable {

  /// Presentation time relative to the beginning of the current path segment.
  let time: TimeInterval

  /// Observed scalar path coordinate at ``time``.
  let value: Double

  /// Observation confidence from zero through one.
  let confidence: Double
}

/// Fixed-interval constant-velocity Rauch–Tung–Striebel path smoother.
///
/// A Kalman forward pass estimates position and velocity with the actual time
/// interval between adjacent samples. The backward pass then uses observations
/// on both sides of a timestamp, which is appropriate for Farg's completed,
/// offline source analysis. The model minimizes a linear-Gaussian L2 objective;
/// crop constraints are intentionally outside this numeric core.
///
/// - SeeAlso: [Rauch, Tung, and Striebel (1965)](https://doi.org/10.2514/3.3166)
struct StabilizationRTSSmoother: Sendable {

  /// The characteristic response duration of the state-space model.
  let responseTime: TimeInterval

  /// Returns one smoothed scalar value for every input observation.
  ///
  /// Measurement precision is integrated over each sample's trapezoidal PTS
  /// support. Consequently, denser constant- or variable-frame-rate sampling
  /// does not gain influence merely by contributing more observations per
  /// second. Confidence is squared so weak global-motion fits are downweighted
  /// decisively; a zero-confidence observation is omitted from the update.
  func smooth(samples: [StabilizationRTSSample]) throws -> [Double] {
    try Task.checkCancellation()
    try Self.validate(samples, responseTime: responseTime)
    guard samples.count > 2, responseTime >= Self.minimumResponseTime else {
      return samples.map(\.value)
    }

    let temporalSupports = Self.temporalSupports(for: samples)
    // Unit acceleration-noise density makes the discrete observation variance
    // R = responseTime⁴ / (temporalSupport × confidence²).
    let measurementNoiseDensity = pow(responseTime, 4)
    guard measurementNoiseDensity.isFinite else {
      throw StabilizationError.cannotSmoothCameraPath
    }
    guard measurementNoiseDensity > 0 else { return samples.map(\.value) }

    let firstMeasurementVariance = try Self.measurementVariance(
      for: samples[0],
      temporalSupport: temporalSupports[0],
      measurementNoiseDensity: measurementNoiseDensity,
      anchorsSegmentOrigin: true
    )
    guard let firstMeasurementVariance else {
      throw StabilizationError.cannotSmoothCameraPath
    }

    let velocityAnchorIndex = samples.indices.dropFirst().first { index in
      Self.observationPrecision(samples[index].confidence)
        > Self.minimumObservationPrecision
    }
    let initialElapsedTime: TimeInterval
    let initialVelocity: Double
    if let velocityAnchorIndex {
      initialElapsedTime = samples[velocityAnchorIndex].time - samples[0].time
      initialVelocity =
        (samples[velocityAnchorIndex].value - samples[0].value)
        / initialElapsedTime
    } else {
      initialElapsedTime = samples[1].time - samples[0].time
      initialVelocity = 0
    }
    let initialVelocityVariance =
      Self.diffuseVelocityVarianceMultiplier
      * firstMeasurementVariance
      / (initialElapsedTime * initialElapsedTime)

    var filteredStates = Array(
      repeating: State(position: 0, velocity: 0),
      count: samples.count
    )
    var filteredCovariances = Array(
      repeating: Covariance(position: 0, cross: 0, velocity: 0),
      count: samples.count
    )
    var predictedStates = filteredStates
    var predictedCovariances = filteredCovariances

    filteredStates[0] = State(
      position: samples[0].value,
      velocity: initialVelocity
    )
    filteredCovariances[0] = Covariance(
      position: firstMeasurementVariance,
      cross: 0,
      velocity: initialVelocityVariance
    )
    predictedStates[0] = filteredStates[0]
    predictedCovariances[0] = filteredCovariances[0]

    for index in samples.indices.dropFirst() {
      if index.isMultiple(of: Self.cancellationStride) {
        try Task.checkCancellation()
      }
      let elapsedTime = samples[index].time - samples[index - 1].time
      let predictedState = filteredStates[index - 1].predicted(
        after: elapsedTime
      )
      let predictedCovariance = filteredCovariances[index - 1].predicted(
        after: elapsedTime,
        processNoiseDensity: 1
      )
      guard predictedState.isFinite, predictedCovariance.isFinite else {
        throw StabilizationError.cannotSmoothCameraPath
      }
      predictedStates[index] = predictedState
      predictedCovariances[index] = predictedCovariance

      guard
        let measurementVariance = try Self.measurementVariance(
          for: samples[index],
          temporalSupport: temporalSupports[index],
          measurementNoiseDensity: measurementNoiseDensity,
          anchorsSegmentOrigin: false
        )
      else {
        filteredStates[index] = predictedState
        filteredCovariances[index] = predictedCovariance
        continue
      }

      let innovationVariance = predictedCovariance.position + measurementVariance
      guard innovationVariance.isFinite, innovationVariance > 0 else {
        throw StabilizationError.cannotSmoothCameraPath
      }
      let positionGain = predictedCovariance.position / innovationVariance
      let velocityGain = predictedCovariance.cross / innovationVariance
      let innovation = samples[index].value - predictedState.position
      let filteredState = State(
        position: predictedState.position + positionGain * innovation,
        velocity: predictedState.velocity + velocityGain * innovation
      )
      let filteredCovariance = predictedCovariance.updatedUsingJosephForm(
        positionGain: positionGain,
        velocityGain: velocityGain,
        measurementVariance: measurementVariance
      )
      guard filteredState.isFinite, filteredCovariance.isFinite else {
        throw StabilizationError.cannotSmoothCameraPath
      }
      filteredStates[index] = filteredState
      filteredCovariances[index] = filteredCovariance
    }

    var smoothedStates = filteredStates
    for index in samples.indices.dropLast().reversed() {
      if index.isMultiple(of: Self.cancellationStride) {
        try Task.checkCancellation()
      }
      let elapsedTime = samples[index + 1].time - samples[index].time
      let inversePrediction = try predictedCovariances[index + 1].inverted()
      let smoothingGain = filteredCovariances[index]
        .multipliedByTransitionTranspose(elapsedTime: elapsedTime)
        .multiplied(by: inversePrediction)
      let predictionError = smoothedStates[index + 1]
        .subtracting(predictedStates[index + 1])
      let smoothedState = filteredStates[index]
        .adding(smoothingGain.applying(to: predictionError))
      guard smoothedState.isFinite else {
        throw StabilizationError.cannotSmoothCameraPath
      }
      smoothedStates[index] = smoothedState
    }
    return smoothedStates.map(\.position)
  }

  private static let cancellationStride = 256
  private static let diffuseVelocityVarianceMultiplier = 1e6
  private static let minimumObservationPrecision = 1e-12
  private static let minimumResponseTime: TimeInterval = 1e-6

  private static func validate(
    _ samples: [StabilizationRTSSample],
    responseTime: TimeInterval
  ) throws {
    guard responseTime.isFinite, responseTime >= 0 else {
      throw StabilizationError.cannotSmoothCameraPath
    }
    for sample in samples {
      guard
        sample.time.isFinite,
        sample.value.isFinite,
        sample.confidence.isFinite,
        (0...1).contains(sample.confidence)
      else {
        throw StabilizationError.cannotSmoothCameraPath
      }
    }
    for (previous, current) in zip(samples, samples.dropFirst())
    where current.time <= previous.time {
      throw StabilizationError.cannotSmoothCameraPath
    }
  }

  private static func temporalSupports(
    for samples: [StabilizationRTSSample]
  ) -> [TimeInterval] {
    samples.indices.map { index in
      if index == samples.startIndex {
        return (samples[index + 1].time - samples[index].time) / 2
      }
      if index == samples.index(before: samples.endIndex) {
        return (samples[index].time - samples[index - 1].time) / 2
      }
      return (samples[index + 1].time - samples[index - 1].time) / 2
    }
  }

  private static func observationPrecision(_ confidence: Double) -> Double {
    confidence * confidence
  }

  private static func measurementVariance(
    for sample: StabilizationRTSSample,
    temporalSupport: TimeInterval,
    measurementNoiseDensity: Double,
    anchorsSegmentOrigin: Bool
  ) throws -> Double? {
    let precision = anchorsSegmentOrigin ? 1 : observationPrecision(sample.confidence)
    guard precision > minimumObservationPrecision else { return nil }
    let variance = measurementNoiseDensity / (temporalSupport * precision)
    guard variance.isFinite, variance > 0 else {
      throw StabilizationError.cannotSmoothCameraPath
    }
    return variance
  }
}

/// Position and velocity for one scalar camera-path coordinate.
private struct State {
  var position: Double
  var velocity: Double

  var isFinite: Bool {
    position.isFinite && velocity.isFinite
  }

  func predicted(after elapsedTime: TimeInterval) -> State {
    State(
      position: position + velocity * elapsedTime,
      velocity: velocity
    )
  }

  func adding(_ other: State) -> State {
    State(
      position: position + other.position,
      velocity: velocity + other.velocity
    )
  }

  func subtracting(_ other: State) -> State {
    State(
      position: position - other.position,
      velocity: velocity - other.velocity
    )
  }
}

/// Symmetric covariance of scalar path position and velocity.
private struct Covariance {
  var position: Double
  var cross: Double
  var velocity: Double

  var isFinite: Bool {
    position.isFinite && cross.isFinite && velocity.isFinite
  }

  func predicted(
    after elapsedTime: TimeInterval,
    processNoiseDensity: Double
  ) -> Covariance {
    let elapsedTimeSquared = elapsedTime * elapsedTime
    let elapsedTimeCubed = elapsedTimeSquared * elapsedTime
    return Covariance(
      position:
        position
        + 2 * elapsedTime * cross
        + elapsedTimeSquared * velocity
        + processNoiseDensity * elapsedTimeCubed / 3,
      cross:
        cross
        + elapsedTime * velocity
        + processNoiseDensity * elapsedTimeSquared / 2,
      velocity: velocity + processNoiseDensity * elapsedTime
    )
  }

  func updatedUsingJosephForm(
    positionGain: Double,
    velocityGain: Double,
    measurementVariance: Double
  ) -> Covariance {
    let retainedPosition = 1 - positionGain
    let negativeVelocityGain = -velocityGain
    return Covariance(
      position:
        retainedPosition * retainedPosition * position
        + positionGain * positionGain * measurementVariance,
      cross:
        retainedPosition * position * negativeVelocityGain
        + retainedPosition * cross
        + positionGain * velocityGain * measurementVariance,
      velocity: (negativeVelocityGain * position + cross) * negativeVelocityGain
        + negativeVelocityGain * cross
        + velocity
        + velocityGain * velocityGain * measurementVariance
    )
  }

  func multipliedByTransitionTranspose(
    elapsedTime: TimeInterval
  ) -> Matrix2By2 {
    Matrix2By2(
      row0Column0: position + elapsedTime * cross,
      row0Column1: cross,
      row1Column0: cross + elapsedTime * velocity,
      row1Column1: velocity
    )
  }

  func inverted() throws -> Matrix2By2 {
    let normalization = max(abs(position), abs(cross), abs(velocity))
    guard normalization.isFinite, normalization > 0 else {
      throw StabilizationError.cannotSmoothCameraPath
    }
    let normalizedPosition = position / normalization
    let normalizedCross = cross / normalization
    let normalizedVelocity = velocity / normalization
    let determinant =
      normalizedPosition * normalizedVelocity
      - normalizedCross * normalizedCross
    guard determinant.isFinite, determinant > 0 else {
      throw StabilizationError.cannotSmoothCameraPath
    }
    let inverseScale = 1 / (normalization * determinant)
    return Matrix2By2(
      row0Column0: normalizedVelocity * inverseScale,
      row0Column1: -normalizedCross * inverseScale,
      row1Column0: -normalizedCross * inverseScale,
      row1Column1: normalizedPosition * inverseScale
    )
  }
}

/// Dense two-by-two matrix used by the RTS backward gain.
private struct Matrix2By2 {
  var row0Column0: Double
  var row0Column1: Double
  var row1Column0: Double
  var row1Column1: Double

  func multiplied(by other: Matrix2By2) -> Matrix2By2 {
    Matrix2By2(
      row0Column0:
        row0Column0 * other.row0Column0
        + row0Column1 * other.row1Column0,
      row0Column1:
        row0Column0 * other.row0Column1
        + row0Column1 * other.row1Column1,
      row1Column0:
        row1Column0 * other.row0Column0
        + row1Column1 * other.row1Column0,
      row1Column1:
        row1Column0 * other.row0Column1
        + row1Column1 * other.row1Column1
    )
  }

  func applying(to state: State) -> State {
    State(
      position:
        row0Column0 * state.position
        + row0Column1 * state.velocity,
      velocity:
        row1Column0 * state.position
        + row1Column1 * state.velocity
    )
  }
}
