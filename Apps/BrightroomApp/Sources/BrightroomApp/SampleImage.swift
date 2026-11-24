#if DEBUG
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A generated photo for visual checks, which `-openSampleImage YES` opens: a
/// lake under mountain ridges at sunset, 2400 × 1600 pixels, with a gray
/// boulder on the shore for the gray point, and a date taken in its EXIF, as
/// a camera writes one.
nonisolated enum SampleImage {

  private static let size = CGSize(width: 2400, height: 1600)

  /// The photo, encoded as a JPEG.
  @concurrent
  static func makeJPEGData() async -> Data {
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
    let properties: [CFString: Any] = [
      kCGImageDestinationLossyCompressionQuality: 0.9,
      kCGImagePropertyExifDictionary: [
        kCGImagePropertyExifDateTimeOriginal: "2026:11:24 16:38:00"
      ],
    ]
    CGImageDestinationAddImage(destination, drawLandscape(), properties as CFDictionary)
    CGImageDestinationFinalize(destination)
    return data as Data
  }

  private static func drawLandscape() -> CGImage {
    let context = CGContext(
      data: nil,
      width: Int(size.width),
      height: Int(size.height),
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    // Core Graphics' origin is at the bottom left.
    let horizon = size.height * 0.42
    let sun = CGPoint(x: size.width * 0.66, y: horizon + size.height * 0.1)

    // The sky, deep blue overhead to a warm glow at the horizon, with the
    // sun low over the ridges.
    context.drawLinearGradient(
      gradient([(0.10, 0.18, 0.38, 1), (0.42, 0.55, 0.78, 1), (0.98, 0.72, 0.46, 1)], locations: [0, 0.6, 1]),
      start: CGPoint(x: 0, y: size.height),
      end: CGPoint(x: 0, y: horizon),
      options: []
    )
    context.drawRadialGradient(
      gradient([(1, 0.93, 0.76, 0.9), (1, 0.80, 0.55, 0)], locations: [0, 1]),
      startCenter: sun,
      startRadius: 0,
      endCenter: sun,
      endRadius: size.height * 0.45,
      options: []
    )
    context.setFillColor(CGColor(srgbRed: 1, green: 0.97, blue: 0.88, alpha: 1))
    context.fillEllipse(in: CGRect(x: sun.x - 46, y: sun.y - 46, width: 92, height: 92))

    // The lake: the sky's colors, darker, down to deep blue at the shore.
    context.drawLinearGradient(
      gradient([(0.70, 0.52, 0.42, 1), (0.08, 0.14, 0.24, 1)], locations: [0, 1]),
      start: CGPoint(x: 0, y: horizon),
      end: .zero,
      options: []
    )

    // Ridges, darker and taller as they come closer, each over its
    // reflection in the lake.
    let ridges: [(height: Double, phase: Double, color: (Double, Double, Double))] = [
      (0.16, 1.3, (0.56, 0.53, 0.67)),
      (0.12, 2.9, (0.33, 0.35, 0.48)),
      (0.07, 4.1, (0.16, 0.22, 0.20)),
    ]
    for ridge in ridges {
      let path = ridgePath(height: size.height * ridge.height, phase: ridge.phase, horizon: horizon)
      let (red, green, blue) = ridge.color

      context.saveGState()
      context.translateBy(x: 0, y: 2 * horizon)
      context.scaleBy(x: 1, y: -1)
      context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 0.45))
      context.addPath(path)
      context.fillPath()
      context.restoreGState()

      context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
      context.addPath(path)
      context.fillPath()
    }

    // The sun's reflection, broken into ripples.
    var generator = SeededGenerator(seed: 7)
    for _ in 0..<70 {
      let depth = Double.random(in: 0.02...0.30, using: &generator)
      let width = (1 - depth * 2) * Double.random(in: 40...220, using: &generator)
      let offset = Double.random(in: -1...1, using: &generator) * 90 * (1 + depth * 3)
      context.setFillColor(CGColor(srgbRed: 1, green: 0.86, blue: 0.62, alpha: 0.55 * (1 - depth * 2.5)))
      context.fill(
        CGRect(x: sun.x + offset - width / 2, y: horizon - size.height * depth, width: width, height: 5)
      )
    }

    // The shore, and a neutral gray boulder on it.
    let shore = CGMutablePath()
    shore.move(to: .zero)
    shore.addLine(to: CGPoint(x: 0, y: size.height * 0.13))
    shore.addCurve(
      to: CGPoint(x: size.width, y: size.height * 0.07),
      control1: CGPoint(x: size.width * 0.35, y: size.height * 0.16),
      control2: CGPoint(x: size.width * 0.65, y: size.height * 0.04)
    )
    shore.addLine(to: CGPoint(x: size.width, y: 0))
    shore.closeSubpath()
    context.setFillColor(CGColor(srgbRed: 0.11, green: 0.12, blue: 0.10, alpha: 1))
    context.addPath(shore)
    context.fillPath()

    let boulder = CGRect(x: size.width * 0.18, y: size.height * 0.07, width: 360, height: 210)
    context.saveGState()
    context.addEllipse(in: boulder)
    context.clip()
    context.drawRadialGradient(
      gradient([(0.68, 0.68, 0.68, 1), (0.34, 0.34, 0.34, 1)], locations: [0, 1]),
      startCenter: CGPoint(x: boulder.midX - 50, y: boulder.midY + 40),
      startRadius: 0,
      endCenter: CGPoint(x: boulder.midX, y: boulder.midY),
      endRadius: boulder.width * 0.6,
      options: [.drawsAfterEndLocation]
    )
    context.restoreGState()

    return context.makeImage()!
  }

  /// A ridge line across the photo, standing on the horizon.
  private static func ridgePath(height: Double, phase: Double, horizon: Double) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 0, y: horizon))
    for x in stride(from: 0, through: size.width, by: 8) {
      let t = x / size.width
      let shape = 0.55 * sin(t * 9 + phase) + 0.30 * sin(t * 23 + phase * 2) + 0.15 * sin(t * 61 + phase * 3)
      path.addLine(to: CGPoint(x: x, y: horizon + height * (0.6 + 0.4 * shape)))
    }
    path.addLine(to: CGPoint(x: size.width, y: horizon))
    path.closeSubpath()
    return path
  }

  private static func gradient(_ colors: [(Double, Double, Double, Double)], locations: [CGFloat]) -> CGGradient {
    CGGradient(
      colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
      colors: colors.map { CGColor(srgbRed: $0.0, green: $0.1, blue: $0.2, alpha: $0.3) } as CFArray,
      locations: locations
    )!
  }

  /// The same numbers on every run, so every sample looks the same.
  private struct SeededGenerator: RandomNumberGenerator {

    private var state: UInt64

    init(seed: UInt64) {
      self.state = seed
    }

    /// SplitMix64.
    mutating func next() -> UInt64 {
      state &+= 0x9E37_79B9_7F4A_7C15
      var z = state
      z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
      z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
      return z ^ (z >> 31)
    }
  }
}
#endif
