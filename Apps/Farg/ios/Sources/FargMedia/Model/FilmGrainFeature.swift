//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import CoreImage
import Foundation

/// A parametric film-grain effect evaluated over one video frame.
///
/// The feature stores only authored parameters. Frame time arrives through
/// `FeatureEvaluationContext`, allowing the same feature to render
/// deterministic still images and time-varying video without rewriting its
/// authored values. Unlike Optical Flow motion blur, grain needs no temporal
/// neighbors or device-support gate. ``FilmGrainSettings`` owns the editor's
/// switch and the supported range.
package nonisolated struct FilmGrainFeature: ImageEffect, Equatable {

  /// The visibility of the grain texture.
  package var intensity: Int

  /// The relative grain-particle size.
  ///
  /// The rendered pitch resolves against the output height, so the
  /// fixed-1080p preview and the source-resolution export show the same
  /// texture scale.
  package var size: Int

  /// Evaluates the film-grain kernel at the frame time supplied by the renderer.
  package func apply(
    to image: CIImage,
    context: FeatureEvaluationContext
  ) throws -> CIImage {
    try FilmGrainRenderer.apply(
      to: image,
      renderExtent: image.extent,
      presentationTime: context.presentationTime,
      intensity: intensity,
      size: size
    )
  }
}
