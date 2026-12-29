import CoreGraphics
import Foundation
import simd

/// Pictures of the light, for places that cannot run its shader.
///
/// They are drawn on the CPU. iOS refuses GPU work from the background, where
/// a widget extension always is: a picture made with the shader comes out black
/// there, without an error.
nonisolated enum SkyLightPicture {

  /// Draws the light in standard dynamic range.
  ///
  /// - Parameters:
  ///   - part: The points of the light to draw, where the rest will not be seen.
  ///   - motionTime: The seconds the light has moved, where 0 is the light at rest.
  ///   - isCapsule: Whether the light is that of a capsule, which the caller cuts out.
  ///   - exposure: How far an HDR display raises the light. What exceeds the standard
  ///     range is brought back into it.
  ///   - grain: The strength of a print's grain, where 0 is none.
  ///   - grainSeed: Keeps pictures that lie side by side from sharing one grain.
  /// - Returns: An 8-bit Display P3 picture, or `nil` when it could not be drawn.
  static func draw(
    form: SkyLightForm,
    sky: SkyEphemeris,
    coordinate: GeographicCoordinate,
    pattern: SkyPattern,
    size: CGSize,
    scale: CGFloat,
    part: CGRect? = nil,
    motionTime: TimeInterval = 0,
    isCapsule: Bool = false,
    exposure: Float = 1,
    grain: Float = 0,
    grainSeed: UInt32 = 0
  ) -> CGImage? {
    let composition = SkyComposition(sky: sky, coordinate: coordinate, size: size)
    let whole = CGRect(
      x: 0, y: 0, width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    let drawn = part.map {
      $0.applying(CGAffineTransform(scaleX: scale, y: scale)).integral.intersection(whole)
    } ?? whole
    guard
      let context = CGContext(
        data: nil,
        width: Int(drawn.width),
        height: Int(drawn.height),
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.displayP3)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
      ),
      let pixels = context.data
    else { return nil }

    let hasLitSides =
      switch form {
      case .edge: false
      case .sides: true
      }
    SkyLightRender(
      pixels.assumingMemoryBound(to: UInt8.self),
      context.width,
      context.height,
      context.bytesPerRow,
      Int(whole.width),
      Int(whole.height),
      Int(drawn.minX),
      Int(drawn.minY),
      Float(scale),
      hasLitSides,
      Float(SkyComposition.initialMotionTime + motionTime),
      Float(pattern.day),
      // A still picture has no change of days to soften.
      SIMD4(pattern.bends, 1),
      SIMD4(lowHalf: composition.sunDirection, highHalf: SIMD2(composition.sunFill, composition.sunHeight)),
      SIMD4(lowHalf: composition.moonDirection, highHalf: SIMD2(composition.moonFill, composition.moonFullness)),
      composition.moonPresence,
      composition.borderSpread,
      isCapsule,
      composition.palette.stops.flatMap { [Float($0.x), Float($0.y), Float($0.z)] },
      exposure,
      grain,
      grainSeed
    )
    return context.makeImage()
  }
}
