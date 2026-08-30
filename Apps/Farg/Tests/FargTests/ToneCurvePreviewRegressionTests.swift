import BrightroomParametric
import CoreImage
import Foundation
import Testing
import ToneCurveCore

@testable import Farg

/// Guards the live Preview boundary where a neutral document becomes active.
///
/// Renderer-unit coverage proves the sampled Metal curve itself. This suite
/// additionally exercises the document source and video-frame facade used by
/// both the Simulator surface and the physical-device composition.
@Suite("Tone Curve Preview regression", .serialized)
struct ToneCurvePreviewRegressionTests {

  private static let extent = CGRect(x: 0, y: 0, width: 640, height: 360)

  /// A first graph drag edits the initially selected black endpoint. Moving it
  /// inward must clip to its authored output rather than extrapolating the
  /// entire midtone frame below black.
  @Test
  func liveDocumentUpdateKeepsMovedEndpointPlateauVisible() throws {
    let neutralDocument = Self.document(value: .neutral)
    let documentSource = ParametricDocumentSource(document: neutralDocument)
    let renderer = ParametricVideoRenderer()
    let input = CIImage(
      color: CIColor(red: 0.18, green: 0.18, blue: 0.18, alpha: 1)
    )
    .cropped(to: Self.extent)

    let neutral = try renderer.makeFrameImage(
      from: input,
      document: documentSource.snapshot(),
      renderExtent: Self.extent
    )

    var y = ToneCurve()
    y.movePoint(id: .blackEndpoint, input: 0.8, output: 0.4)
    documentSource.update(
      document: Self.document(value: ToneCurveEditorValue(y: y))
    )
    let adjusted = try renderer.makeFrameImage(
      from: input,
      document: documentSource.snapshot(),
      renderExtent: Self.extent
    )

    let neutralPixel = Self.centerPixel(of: neutral)
    let adjustedPixel = Self.centerPixel(of: adjusted)

    #expect(Self.isFinite(adjustedPixel))
    #expect(adjustedPixel.w >= 0.99)
    #expect(max(adjustedPixel.x, max(adjustedPixel.y, adjustedPixel.z)) > 0.02)
    #expect(Self.maximumDelta(neutralPixel, adjustedPixel) > 0.02)
  }

  /// Builds the same single-feature document shape that the editor recipe uses.
  private static func document(
    value: ToneCurveEditorValue
  ) -> EditingDocument {
    EditingDocument(
      mainTree: MainTree(
        features: [
          .effect(FargToneCurveFeature(value: value))
        ]
      )
    )
  }

  /// Materializes the complete Preview-sized recipe through Farg's production
  /// half-float context, then reads the center pixel from an RGBA Float buffer.
  private static func centerPixel(of image: CIImage) -> SIMD4<Double> {
    let width = Int(extent.width)
    let height = Int(extent.height)
    var components = [Float](repeating: 0, count: width * height * 4)
    components.withUnsafeMutableBytes { bytes in
      FargCIContext.shared.render(
        image,
        toBitmap: bytes.baseAddress!,
        rowBytes: width * MemoryLayout<SIMD4<Float>>.stride,
        bounds: extent,
        format: .RGBAf,
        colorSpace: nil
      )
    }
    let offset = ((height / 2) * width + width / 2) * 4
    return SIMD4(
      Double(components[offset]),
      Double(components[offset + 1]),
      Double(components[offset + 2]),
      Double(components[offset + 3])
    )
  }

  private static func isFinite(_ value: SIMD4<Double>) -> Bool {
    value.x.isFinite && value.y.isFinite
      && value.z.isFinite && value.w.isFinite
  }

  private static func maximumDelta(
    _ lhs: SIMD4<Double>,
    _ rhs: SIMD4<Double>
  ) -> Double {
    max(
      abs(lhs.x - rhs.x),
      abs(lhs.y - rhs.y),
      abs(lhs.z - rhs.z),
      abs(lhs.w - rhs.w)
    )
  }
}
