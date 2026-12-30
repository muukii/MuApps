import CoreGraphics
import CoreTransferable
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A moment of the light as a still picture in standard dynamic range.
nonisolated struct Poster: Equatable, Sendable {

  struct DrawingError: Error {}

  let moment: PosterMoment
  let style: PosterStyle
  let format: PosterFormat
  let typeface: PosterTypeface
  let hasGrain: Bool

  /// - Parameter scale: The pixels for each point of the poster's format.
  @concurrent
  func image(scale: CGFloat) async throws -> CGImage {
    guard
      let canvas = PosterCanvas(
        moment: moment, format: format, typeface: typeface, hasGrain: hasGrain, scale: scale)
    else {
      throw DrawingError()
    }
    try style.draw(on: canvas)
    guard let image = canvas.makeImage() else { throw DrawingError() }
    return image
  }

  /// The poster in full size, 2160 pixels wide in Display P3.
  @concurrent
  func jpegData() async throws -> Data {
    let image = try await image(scale: 3)
    let data = NSMutableData()
    guard
      let destination = CGImageDestinationCreateWithData(
        data, UTType.jpeg.identifier as CFString, 1, nil)
    else { throw DrawingError() }
    CGImageDestinationAddImage(
      destination, image,
      [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary
    )
    guard CGImageDestinationFinalize(destination) else { throw DrawingError() }
    return data as Data
  }
}

/// Drawn only once a place to share it with has been chosen.
nonisolated extension Poster: Transferable {

  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .jpeg) { try await $0.jpegData() }
      .suggestedFileName {
        let time = $0.moment.time.replacing(":", with: ".")
        return "Dusklit \($0.moment.dayAndYear) \(time).jpg"
      }
  }
}
