//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import CoreGraphics
import CoreImage
import CoreMedia
import Foundation

/// Converts resolution-independent stabilization samples into render geometry.
///
/// Stabilization plans use centered coordinates whose unit is the source
/// display's longer dimension. This adapter conjugates that mapping into the
/// requested Core Image extent, including the small unequal x/y scale that can
/// arise after render dimensions are rounded to whole pixels. It deliberately
/// crops instead of clamping so the planner's no-black-border contract remains
/// observable rather than being hidden by edge replication.
public enum StabilizationRenderTransform {

  /// Returns the pixel-space affine transform for one plan sample.
  ///
  /// - Parameters:
  ///   - sample: Resolution-independent source-to-output correction.
  ///   - sourceDisplaySize: Original display-oriented geometry used by analysis.
  ///   - renderExtent: Display-oriented Core Image output rectangle.
  public static func affineTransform(
    for sample: StabilizationPlanSample,
    sourceDisplaySize: CGSize,
    renderExtent: CGRect
  ) throws -> CGAffineTransform {
    try validate(sourceDisplaySize: sourceDisplaySize)
    try validate(renderExtent: renderExtent)

    let normalizedTransform = sample.sourceToOutputTransform.affineTransform
    let longerSourceDimension = max(
      sourceDisplaySize.width,
      sourceDisplaySize.height
    )
    let normalizedToRenderX =
      renderExtent.width * longerSourceDimension / sourceDisplaySize.width
    let normalizedToRenderY =
      renderExtent.height * longerSourceDimension / sourceDisplaySize.height
    let center = CGPoint(x: renderExtent.midX, y: renderExtent.midY)

    let a = normalizedTransform.a
    let b = normalizedTransform.b * normalizedToRenderY / normalizedToRenderX
    let c = normalizedTransform.c * normalizedToRenderX / normalizedToRenderY
    let d = normalizedTransform.d
    return CGAffineTransform(
      a: a,
      b: b,
      c: c,
      d: d,
      tx:
        center.x - a * center.x - c * center.y
        + normalizedToRenderX * normalizedTransform.tx,
      ty:
        center.y - b * center.x - d * center.y
        + normalizedToRenderY * normalizedTransform.ty
    )
  }

  /// Applies one plan sample to a display-oriented Core Image frame.
  ///
  /// The input image is expected to occupy `renderExtent` before correction.
  /// The returned image is always cropped back to that exact rectangle.
  public static func apply(
    _ sample: StabilizationPlanSample,
    sourceDisplaySize: CGSize,
    to image: CIImage,
    renderExtent: CGRect
  ) throws -> CIImage {
    let transform = try affineTransform(
      for: sample,
      sourceDisplaySize: sourceDisplaySize,
      renderExtent: renderExtent
    )
    return image.transformed(by: transform).cropped(to: renderExtent)
  }

  /// Evaluates and applies one complete plan at a source presentation time.
  public static func apply(
    _ plan: StabilizationPlan,
    at presentationTime: CMTime,
    to image: CIImage,
    renderExtent: CGRect
  ) throws -> CIImage {
    let sample = try plan.sample(at: presentationTime)
    return try apply(
      sample,
      sourceDisplaySize: plan.sourceDisplaySize,
      to: image,
      renderExtent: renderExtent
    )
  }

  private static func validate(sourceDisplaySize: CGSize) throws {
    guard
      sourceDisplaySize.width.isFinite,
      sourceDisplaySize.height.isFinite,
      sourceDisplaySize.width > 0,
      sourceDisplaySize.height > 0
    else {
      throw StabilizationError.invalidSourceSize(sourceDisplaySize)
    }
  }

  private static func validate(renderExtent: CGRect) throws {
    guard
      renderExtent.origin.x.isFinite,
      renderExtent.origin.y.isFinite,
      renderExtent.width.isFinite,
      renderExtent.height.isFinite,
      renderExtent.width > 0,
      renderExtent.height > 0
    else {
      throw StabilizationRenderError.invalidRenderExtent(renderExtent)
    }
  }
}
