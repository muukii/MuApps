import CoreGraphics
import simd

/// Pictures of the light, for places that cannot run its shader.
///
/// They are drawn on the CPU. iOS refuses GPU work from the background, where
/// a widget extension always is: a picture made with the shader comes out black
/// there, without an error.
nonisolated enum SkyLightPicture {

  /// Draws the light at rest in standard dynamic range.
  ///
  /// - Returns: An 8-bit Display P3 picture, or `nil` when it could not be drawn.
  static func draw(
    form: SkyLightForm,
    sky: SkyEphemeris,
    coordinate: GeographicCoordinate,
    pattern: SkyPattern,
    size: CGSize,
    scale: CGFloat
  ) -> CGImage? {
    let composition = SkyComposition(sky: sky, coordinate: coordinate, size: size)
    guard
      let context = CGContext(
        data: nil,
        width: Int((size.width * scale).rounded()),
        height: Int((size.height * scale).rounded()),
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
      Float(scale),
      hasLitSides,
      Float(SkyComposition.initialMotionTime),
      Float(pattern.day),
      // A still picture has no change of days to soften.
      SIMD4(pattern.bends, 1),
      SIMD4(lowHalf: composition.sunDirection, highHalf: SIMD2(composition.sunFill, composition.sunHeight)),
      SIMD4(lowHalf: composition.moonDirection, highHalf: SIMD2(composition.moonFill, composition.moonFullness)),
      composition.moonPresence,
      composition.borderSpread,
      composition.palette.stops.flatMap { [Float($0.x), Float($0.y), Float($0.z)] }
    )
    return context.makeImage()
  }
}
