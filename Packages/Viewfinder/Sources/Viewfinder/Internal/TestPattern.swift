import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The simulated camera's picture: color bars, a gray ramp, and a ball that circles with
/// `phase`, drawn the same way on the preview layer and into each simulated photo.
enum TestPattern {
  static let bars: [(red: Double, green: Double, blue: Double)] = [
    (0.75, 0.75, 0.75), (0.75, 0.75, 0), (0, 0.75, 0.75), (0, 0.75, 0),
    (0.75, 0, 0.75), (0.75, 0, 0), (0, 0, 0.75),
  ]

  /// Draws into `rect`. The ball completes one orbit per unit of `phase`.
  static func draw(in context: CGContext, rect: CGRect, phase: Double) {
    let barHeight = rect.height * 0.7
    let barWidth = rect.width / Double(bars.count)
    for (index, bar) in bars.enumerated() {
      context.setFillColor(red: bar.red, green: bar.green, blue: bar.blue, alpha: 1)
      context.fill(CGRect(x: rect.minX + barWidth * Double(index), y: rect.minY, width: barWidth.rounded(.up), height: barHeight))
    }
    let steps = 12
    let stepWidth = rect.width / Double(steps)
    for step in 0..<steps {
      let gray = Double(step) / Double(steps - 1)
      context.setFillColor(red: gray, green: gray, blue: gray, alpha: 1)
      context.fill(CGRect(x: rect.minX + stepWidth * Double(step), y: rect.minY + barHeight, width: stepWidth.rounded(.up), height: rect.height - barHeight))
    }
    let radius = min(rect.width, rect.height) * 0.08
    let orbit = min(rect.width, rect.height) * 0.3
    let angle = phase * 2 * .pi
    let center = CGPoint(x: rect.midX + cos(angle) * orbit, y: rect.midY + sin(angle) * orbit)
    context.setFillColor(red: 1, green: 0.45, blue: 0, alpha: 1)
    context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
  }

  /// The pattern as a sensor image of `width` × `height` pixels.
  static func image(width: Int, height: Int, phase: Double, mirrored: Bool) -> CGImage? {
    guard
      let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
      )
    else { return nil }
    if mirrored {
      context.translateBy(x: Double(width), y: 0)
      context.scaleBy(x: -1, y: 1)
    }
    draw(in: context, rect: CGRect(x: 0, y: 0, width: width, height: height), phase: phase)
    return context.makeImage()
  }

  /// Where the ball is now, so the preview and a photo taken from it agree.
  static func phase(at date: Date = .now) -> Double {
    (date.timeIntervalSinceReferenceDate / 6).truncatingRemainder(dividingBy: 1)
  }
}

/// A simulated photo: the test pattern encoded per the camera's options, with the orientation
/// tag a portrait phone writes, so the delivery path matches hardware.
enum SimulatedPhoto {
  static let orientation = CGImagePropertyOrientation.right

  static func make(shot: PhotoShot, options: PhotoOptions, phase: Double) -> Result<Photo, CameraFailure> {
    let sensor = shot.dimensions ?? PhotoResolution(width: 4032, height: 3024)
    guard let image = TestPattern.image(width: sensor.width, height: sensor.height, phase: phase, mirrored: shot.isMirrored) else {
      return .failure(CameraFailure(kind: .photoCapture, message: "The simulated photo could not be rendered."))
    }
    let format: PhotoFormat = shot.format == .jpeg ? .jpeg : .heif
    do {
      let url = try encode(image, format: format, quality: options.jpegQuality ?? 0.9)
      let display = UprightImage.displaySize(width: image.width, height: image.height, orientation: orientation)
      return .success(
        Photo(
          file: CapturedFile(url: url),
          format: format,
          pixelSize: CGSize(width: display.width, height: display.height),
          preview: UprightImage.make(image, orientation: orientation, maxLongSide: PhotoSettingsBuilder.previewLongSide)
        ))
    } catch {
      return .failure(CameraFailure(kind: .photoCapture, message: error.localizedDescription))
    }
  }

  private static func encode(_ image: CGImage, format: PhotoFormat, quality: Double) throws -> URL {
    let (type, fileExtension): (UTType, String) = format == .jpeg ? (.jpeg, "jpg") : (.heic, "heic")
    let url = try CapturedFileStore.makeURL(fileExtension: fileExtension)
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
      throw EncodingError.destination
    }
    let properties: [CFString: Any] = [
      kCGImagePropertyOrientation: orientation.rawValue,
      kCGImageDestinationLossyCompressionQuality: quality,
    ]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
      try? FileManager.default.removeItem(at: url)
      throw EncodingError.finalize
    }
    return url
  }

  private enum EncodingError: Error {
    case destination
    case finalize
  }
}
