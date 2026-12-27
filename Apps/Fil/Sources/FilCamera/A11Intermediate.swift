import CoreImage
import Foundation

/// A file-backed, half-float image. Only the requested regions are uploaded
/// to Core Image, avoiding a 390 MB full-frame IOSurface at 48 MP.
final class A11Intermediate: NSObject {

  private static let pixelBytes = 8
  private let pixels: Data
  private let stride: Int

  private init(file: URL, stride: Int) throws {
    pixels = try Data(contentsOf: file, options: .alwaysMapped)
    self.stride = stride
  }

  static func render(_ image: CIImage, context: CIContext) throws -> CIImage {
    let width = Int(image.extent.width)
    let height = Int(image.extent.height)
    let stride = width * pixelBytes
    let space = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!
    let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try Data().write(to: url)
    // The read-only mapping remains valid after unlink, even while the next
    // pass is consuming it. Failed renders leave no partial file behind.
    defer { try? FileManager.default.removeItem(at: url) }
    let file = try FileHandle(forWritingTo: url)
    defer { try? file.close() }

    let rows = 512
    var buffer = Data(count: stride * rows)
    for top in Swift.stride(from: 0, to: height, by: rows) {
      try autoreleasepool {
        let count = min(rows, height - top)
        try buffer.withUnsafeMutableBytes { bytes in
          let target = CIRenderDestination(
            bitmapData: bytes.baseAddress!, width: width, height: count,
            bytesPerRow: stride, format: .RGBAh
          )
          target.colorSpace = space
          target.isFlipped = true
          let region = CGRect(
            x: image.extent.minX, y: image.extent.maxY - CGFloat(top + count),
            width: CGFloat(width), height: CGFloat(count)
          )
          let task = try context.startTask(toRender: image, from: region, to: target, at: .zero)
          _ = try task.waitUntilCompleted()
        }
        try file.write(contentsOf: buffer.prefix(stride * count))
      }
    }
    let provider = try A11Intermediate(file: url, stride: stride)
    return CIImage(
      imageProvider: provider, size: width, height, format: .RGBAh,
      colorSpace: space, options: [.providerTileSize: 512]
    )
  }

  override func provideImageData(
    _ data: UnsafeMutableRawPointer, bytesPerRow rowBytes: Int,
    origin x: Int, _ y: Int, size width: Int, _ height: Int, userInfo: Any?
  ) {
    pixels.withUnsafeBytes { bytes in
      for row in 0..<height {
        let offset = (y + row) * stride + x * Self.pixelBytes
        data.advanced(by: row * rowBytes).copyMemory(
          from: bytes.baseAddress!.advanced(by: offset), byteCount: width * Self.pixelBytes
        )
      }
    }
  }
}
