//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreMedia
import Foundation

/// Adapts similarity camera paths to the independent scalar RTS numeric core.
enum StabilizationCameraPathSmoother {

  /// Smooths one already-separated camera-path segment on its source PTS.
  static func smooth(
    paths: [StabilizationSimilarityTransform],
    observations: [StabilizationMotionObservation],
    nominalRadius: TimeInterval
  ) throws -> [StabilizationSimilarityTransform] {
    guard
      nominalRadius.isFinite,
      nominalRadius >= 0,
      paths.count == observations.count
    else {
      throw StabilizationError.cannotSmoothCameraPath
    }
    guard paths.count > 1, nominalRadius > 0 else { return paths }
    guard let origin = observations.first else {
      throw StabilizationError.cannotSmoothCameraPath
    }

    let components = paths.map(CameraPathComponents.init)
    let relativeTimes = observations.map {
      ($0.presentationTime - origin.presentationTime).seconds
    }
    let smoother = StabilizationRTSSmoother(
      responseTime: nominalRadius * Self.radiusToResponseTime
    )
    let translationX = try smoother.smooth(
      samples: makeSamples(
        values: components.map(\.translationX),
        relativeTimes: relativeTimes,
        observations: observations
      )
    )
    let translationY = try smoother.smooth(
      samples: makeSamples(
        values: components.map(\.translationY),
        relativeTimes: relativeTimes,
        observations: observations
      )
    )
    let rotationRadians = try smoother.smooth(
      samples: makeSamples(
        values: components.map(\.rotationRadians),
        relativeTimes: relativeTimes,
        observations: observations
      )
    )
    let logScale = try smoother.smooth(
      samples: makeSamples(
        values: components.map(\.logScale),
        relativeTimes: relativeTimes,
        observations: observations
      )
    )

    return try paths.indices.map { index in
      try CameraPathComponents(
        translationX: translationX[index],
        translationY: translationY[index],
        rotationRadians: rotationRadians[index],
        logScale: logScale[index]
      )
      .similarityTransform()
    }
  }

  /// Maps the former local-regression radius to a similar state-space response.
  private static let radiusToResponseTime = 0.375

  private static func makeSamples(
    values: [Double],
    relativeTimes: [TimeInterval],
    observations: [StabilizationMotionObservation]
  ) -> [StabilizationRTSSample] {
    values.indices.map { index in
      StabilizationRTSSample(
        time: relativeTimes[index],
        value: values[index],
        confidence: observations[index].confidence
      )
    }
  }
}

/// Scalar coordinates used to smooth a similarity path without wrapping angles.
private struct CameraPathComponents {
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

  func similarityTransform() throws -> StabilizationSimilarityTransform {
    try StabilizationSimilarityTransform(
      translation: CGPoint(x: translationX, y: translationY),
      rotationRadians: rotationRadians,
      scale: exp(logScale)
    )
  }
}
