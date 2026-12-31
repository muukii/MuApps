// Makes the Apple TV icon and Top Shelf images from the picture of the app icon.
//
//     swift metadata/tv-artwork.swift        (in Apps/AmbientLight/ios)
//
// An Apple TV icon has layers that move against each other under the thumb. Both
// layers show the same picture, the front one only its light, so at rest they add up
// to the picture itself, and on the move the light glides over the shadow.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Pixel { var r, g, b: Double }

struct Picture {

  let side: Int
  let colorSpace: CGColorSpace
  private let values: [UInt16]

  init(contentsOf url: URL) {
    let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
    side = image.width
    colorSpace = image.colorSpace!
    var values = [UInt16](repeating: 0, count: side * side * 4)
    let context = CGContext(
      data: &values, width: side, height: side, bitsPerComponent: 16, bytesPerRow: side * 8,
      space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
    )!
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    self.values = values
  }

  /// The picture is soft everywhere, so a wide average hides the 8 bits it is stored in.
  func color(x: Double, y: Double, reach: Int = 3) -> Pixel {
    var sum = Pixel(r: 0, g: 0, b: 0)
    var weights = 0.0
    let cx = Int(x.rounded(.down)), cy = Int(y.rounded(.down))
    for j in (cy - reach + 1)...(cy + reach) {
      for i in (cx - reach + 1)...(cx + reach) {
        let dx = (Double(i) - x) / Double(reach), dy = (Double(j) - y) / Double(reach)
        let weight = max(0, 1 - dx * dx) * max(0, 1 - dy * dy)
        let index = (min(max(j, 0), side - 1) * side + min(max(i, 0), side - 1)) * 4
        sum.r += weight * Double(values[index])
        sum.g += weight * Double(values[index + 1])
        sum.b += weight * Double(values[index + 2])
        weights += weight
      }
    }
    let scale = 1 / (weights * 65_535)
    return Pixel(r: sum.r * scale, g: sum.g * scale, b: sum.b * scale)
  }
}

enum Layer { case whole, light }

/// SplitMix64 from a fixed start, so that the same picture always gives the same files.
struct Noise: RandomNumberGenerator {

  private var state: UInt64 = 0

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

let root = URL(filePath: FileManager.default.currentDirectoryPath)
let picture = Picture(contentsOf: root.appending(path: "Sources/AmbientLight.icon/Assets/Dusk.png"))
let brand = root.appending(path: "Sources/Assets.xcassets/App Icon & Top Shelf Image.brandassets")

/// - Parameter middle: Which height of the picture lies in the middle, from 0 at the top.
func draw(width: Int, height: Int, middle: Double, layer: Layer, to url: URL) {
  var noise = Noise()
  var bytes = [UInt8](repeating: 0, count: width * height * 4)
  let scale = Double(picture.side) / Double(width)
  let top = middle * Double(picture.side) - Double(height) * scale / 2
  for y in 0..<height {
    for x in 0..<width {
      let color = picture.color(x: (Double(x) + 0.5) * scale - 0.5, y: top + (Double(y) + 0.5) * scale - 0.5)
      let alpha: Double
      switch layer {
      case .whole: alpha = 1
      case .light:
        let light = min(max((color.r - 0.3) / 0.45, 0), 1)
        alpha = light * light * (3 - 2 * light)
      }
      let index = (y * width + x) * 4
      for (offset, value) in [color.r * alpha, color.g * alpha, color.b * alpha].enumerated() {
        let dither = Double.random(in: -0.5...0.5, using: &noise)
        bytes[index + offset] = UInt8(min(max(value * 255 + dither, 0), alpha * 255).rounded())
      }
      bytes[index + 3] = UInt8((alpha * 255).rounded())
    }
  }
  let context = CGContext(
    data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
    space: picture.colorSpace,
    bitmapInfo: (layer == .whole ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue
  )!
  try! FileManager.default.createDirectory(
    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
  let type = url.pathExtension == "jpg" ? UTType.jpeg : .png
  let destination = CGImageDestinationCreateWithURL(
    url as CFURL, type.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(
    destination, context.makeImage()!,
    [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
  precondition(CGImageDestinationFinalize(destination))
}

func write(_ contents: [String: Any], to folder: URL) {
  var contents = contents
  contents["info"] = ["author": "xcode", "version": 1]
  try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let data = try! JSONSerialization.data(
    withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
  try! (data + Data("\n".utf8)).write(to: folder.appending(path: "Contents.json"))
}

func imageSet(
  _ folder: URL, name: String, width: Int, height: Int, scales: [Int], middle: Double,
  layer: Layer, type: String
) {
  let images = scales.map { scale in
    let file = "\(name)@\(scale)x.\(type)"
    draw(
      width: width * scale, height: height * scale, middle: middle, layer: layer,
      to: folder.appending(path: file))
    return ["filename": file, "idiom": "tv", "scale": "\(scale)x"]
  }
  write(["images": images], to: folder)
}

func icon(_ name: String, width: Int, height: Int, scales: [Int]) {
  let stack = brand.appending(path: "\(name).imagestack")
  let layers: [(name: String, layer: Layer)] = [("Front", .light), ("Back", .whole)]
  for entry in layers {
    let folder = stack.appending(path: "\(entry.name).imagestacklayer")
    imageSet(
      folder.appending(path: "Content.imageset"), name: entry.name, width: width, height: height,
      scales: scales, middle: 0.62, layer: entry.layer, type: "png")
    write([:], to: folder)
  }
  write(["layers": layers.map { ["filename": "\($0.name).imagestacklayer"] }], to: stack)
}

icon("App Icon", width: 400, height: 240, scales: [1, 2])
icon("App Icon - App Store", width: 1280, height: 768, scales: [1])
imageSet(
  brand.appending(path: "Top Shelf Image.imageset"), name: "Top Shelf", width: 1920, height: 720,
  scales: [1, 2], middle: 0.66, layer: .whole, type: "jpg")
imageSet(
  brand.appending(path: "Top Shelf Image Wide.imageset"), name: "Top Shelf Wide", width: 2320,
  height: 720, scales: [1, 2], middle: 0.68, layer: .whole, type: "jpg")
write(
  [
    "assets": [
      ["filename": "App Icon - App Store.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "1280x768"],
      ["filename": "App Icon.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "400x240"],
      ["filename": "Top Shelf Image Wide.imageset", "idiom": "tv", "role": "top-shelf-image-wide", "size": "2320x720"],
      ["filename": "Top Shelf Image.imageset", "idiom": "tv", "role": "top-shelf-image", "size": "1920x720"],
    ]
  ], to: brand)
