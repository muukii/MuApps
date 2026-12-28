import CoreGraphics
import Foundation
import SwiftUI
import Testing

@testable import AmbientLight

/// The still pictures that the widget shows.
@MainActor
struct SkyLightPictureTests {

  /// Linear values taken for sRGB ones would turn the light dark and red.
  @Test(arguments: SkyLightForm.allCases)
  func keepsThePaletteOfTheSky(form: SkyLightForm) throws {
    let tokyo = GeographicCoordinate(latitude: 35.7, longitude: 139.8)
    let evening = try Date("2026-12-27T07:20:00Z", strategy: .iso8601)
    let sky = SkyEphemeris(date: evening, coordinate: tokyo)
    let size = CGSize(width: 160, height: 160)
    let picture = try #require(
      SkyLightPicture.draw(form: form, sky: sky, coordinate: tokyo, size: size, scale: 1)
    )
    #expect(picture.width == 160 && picture.height == 160)
    #expect(picture.bitsPerComponent == 8)

    let data = try #require(picture.dataProvider?.data as Data?)
    var darkest = 255
    var brightest = 0
    var deepestRed = 0.0
    for y in 0..<picture.height {
      for x in 0..<picture.width {
        let green = Int(data[y * picture.bytesPerRow + x * 4 + 1])
        darkest = min(darkest, green)
        brightest = max(brightest, green)

        // Red in linear sRGB, where 1 is as far as sRGB goes.
        let linear = (0..<2).map { channel in
          pow((Double(data[y * picture.bytesPerRow + x * 4 + channel]) / 255 + 0.055) / 1.055, 2.4)
        }
        deepestRed = max(deepestRed, 1.2249401763 * linear[0] - 0.2249401763 * linear[1])
      }
    }
    // At sunset the palette's green runs from 0x0c to 0xa0. Without the
    // conversion the brightest would stay below 0x60.
    #expect(brightest > 0x70)
    #expect(darkest < 0x40)
    #expect(picture.colorSpace?.name == CGColorSpace.displayP3)
    #expect(deepestRed > 1.03)
  }

  /// The CPU draws the widget and the GPU draws the app, from one source.
  @Test(arguments: SkyLightForm.allCases, ["2026-12-27T03:00:00Z", "2026-12-27T07:20:00Z", "2026-12-27T14:00:00Z"])
  func matchesTheShader(form: SkyLightForm, time: String) throws {
    let tokyo = GeographicCoordinate(latitude: 35.7, longitude: 139.8)
    let sky = SkyEphemeris(date: try Date(time, strategy: .iso8601), coordinate: tokyo)
    let size = CGSize(width: 160, height: 120)
    let picture = try #require(
      SkyLightPicture.draw(form: form, sky: sky, coordinate: tokyo, size: size, scale: 1)
    )

    let renderer = ImageRenderer(
      content: SkyLightSurface(
        form: form,
        lightFrame: .fullScreen,
        composition: SkyComposition(sky: sky, coordinate: tokyo, size: size),
        size: size,
        motionTime: 0,
        exposure: 1
      )
    )
    renderer.isOpaque = true
    renderer.allowedDynamicRange = .standard
    renderer.colorMode = .extendedLinear

    let drawn = try bytes(of: picture)
    let shaded = try bytes(of: #require(renderer.cgImage))
    #expect(drawn.count == shaded.count)
    let largestDifference = zip(drawn, shaded).map { abs($0 - $1) }.max()
    #expect(try #require(largestDifference) <= 2)
  }

  /// Red, green, blue and an unused value for each pixel, in 8-bit steps of
  /// Display P3.
  ///
  /// The renderer's picture is an HDR one. Drawing it into 8 bits would darken
  /// its highlights to make room for more, so it is read in linear light.
  private func bytes(of image: CGImage) throws -> [Int] {
    let context = try #require(
      CGContext(
        data: nil,
        width: image.width,
        height: image.height,
        bitsPerComponent: 32,
        bytesPerRow: image.width * 16,
        space: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
          | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
      )
    )
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let count = image.width * image.height * 4
    let values = try #require(context.data).bindMemory(to: Float.self, capacity: count)
    return UnsafeBufferPointer(start: values, count: count).map { linear in
      let x = min(max(linear, 0), 1)
      let encoded = x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
      return Int((encoded * 255).rounded())
    }
  }
}
