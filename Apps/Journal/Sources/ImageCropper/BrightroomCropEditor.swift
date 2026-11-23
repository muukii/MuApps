import BrightroomEngine
import BrightroomParametric
import BrightroomUI
import CoreGraphics
import CoreImage
import SwiftUI

/// Owns the Brightroom document that authors and renders one square crop.
///
/// This owner is deliberately concrete and session-scoped: there is one real
/// implementation, and the document outlives SwiftUI updates so the crop the
/// canvas reports always applies to the same source image.
///
/// Mount at most one `ImageCropEditor` for a session at a time. The canvas
/// reports its pending crop to this owner, and the last report is the crop
/// Save renders.
@MainActor
final class BrightroomCropDocument {

  /// The source raster and its square crop.
  var document: ImageEditorDocument

  /// The crop the canvas writes on Apply, as it last reported it.
  ///
  /// Nil until the canvas reports a valid square crop; Save then renders the
  /// document's seeded crop.
  private var pendingCrop: CropFeature?

  private var hasReceivedValidCrop = false

  init(sourceImage: CGImage) {
    // Preserve Tinycurve's explicit no-orientation-normalization contract.
    // The session already decoded the raw pixel raster without applying
    // EXIF metadata, so Brightroom must receive that raster as upright.
    let source = SourceImage(cgImage: sourceImage, orientation: .up)
    var document = ImageEditorDocument(source: source)
    // Seed the document itself with the same square constraint as the UI.
    // This also makes a render deterministic before a test mounts a view;
    // the crop remains owned by the Brightroom document rather than by an
    // app-side fallback renderer.
    document.feature.crop = document.feature.crop.fitted(
      to: .square,
      imageSize: source.pixelSize
    )
    self.document = document
  }

  /// Records a crop the canvas reports and tells whether it is the first
  /// renderable one.
  ///
  /// Rotation and straighten remain unavailable in the current UI contract,
  /// so only an unturned, level square crop is accepted, even though the
  /// document could render those operations.
  func receive(_ guide: ImageEditorCanvas.CropGuide) -> Bool {
    guard
      guide.lockedAspectRatio == .square,
      let crop = guide.pendingCrop,
      crop.quarterTurn == .zero,
      crop.straightenRadians == 0
    else {
      return false
    }

    let extent = crop.rect.standardized
    guard
      extent.isNull == false,
      extent.isInfinite == false,
      extent.minX.isFinite,
      extent.minY.isFinite,
      extent.width > 0,
      extent.height > 0,
      abs(extent.width - extent.height) <= 1
    else {
      return false
    }

    pendingCrop = crop

    guard hasReceivedValidCrop == false else { return false }

    hasReceivedValidCrop = true
    return true
  }

  /// Writes the canvas's pending crop to the document and renders it.
  ///
  /// The pending crop is the value the canvas's Apply writes, so Tinycurve
  /// never reinterprets a copied crop extent in a second rendering
  /// implementation.
  func renderCurrentImage(maximumPixelLength: Int) async throws -> CGImage {
    if let pendingCrop {
      document.feature.crop = pendingCrop
    }
    let document = document
    let rendered = try await document.render(
      options: .init(
        // The crop is evaluated first in the document's feature; this output
        // option then bounds the materialized bitmap. The app-side processor
        // still enforces the exact size for small input.
        resolution: .resize(maxPixelSize: CGFloat(maximumPixelLength)),
        outputFormat: .BGRA8,
        outputColorSpace:
          CGColorSpace(name: CGColorSpace.sRGB)
          ?? CGColorSpaceCreateDeviceRGB(),
        output: .memory
      )
    )
    return try rendered.cgImage
  }
}

extension ImageCropSession {

  func receiveBrightroomCropGuide(_ guide: ImageEditorCanvas.CropGuide) {
    guard brightroomDocument.receive(guide) else { return }

    // The canvas reports its guide outside SwiftUI view updates, so the
    // observable readiness change can be published directly.
    markBrightroomEditorReady()
  }
}

/// The iOS and iPadOS implementation behind `ImageCropEditor`.
///
/// Brightroom owns gesture authoring and the final crop render. Tinycurve
/// continues to own surrounding navigation, explicit Save, output encoding,
/// and the CloudKit publication boundary.
struct BrightroomImageCropEditor: View {

  let session: ImageCropSession

  var body: some View {
    GeometryReader { proxy in
      let viewportLength = min(proxy.size.width, proxy.size.height)

      ImageEditorCanvas(
        document: Binding(
          get: { session.brightroomDocument.document },
          set: { session.brightroomDocument.document = $0 }
        ),
        contentInsets: EdgeInsets(),
        cropInsideOverlay: { _ in
          CircularCropOverlay()
        },
        cropOutsideOverlay: { _ in
          Color.black.opacity(0.55)
        }
      )
      .cropGuideDisabled()
      .lockedAspectRatio(.square)
      .onCropGuideChange { [weak session] guide in
        session?.receiveBrightroomCropGuide(guide)
      }
      .frame(width: viewportLength, height: viewportLength)
      .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
      // Preserve the hosted UIScrollView as an accessibility child. The
      // canvas does not expose a programmatic zoom action, so an adjustable
      // VoiceOver zoom control remains a pre-release follow-up.
      .accessibilityElement(children: .contain)
      .accessibilityLabel(
        Text(
          "Image crop area",
          bundle: #bundle,
          comment: "Accessibility label for the draggable and zoomable profile image crop area."
        )
      )
    }
  }
}

/// Dims every pixel outside the circular avatar presentation boundary.
private struct CircularCropOverlay: View {

  var body: some View {
    ZStack {
      Canvas { context, size in
        context.fill(
          Path(CGRect(origin: .zero, size: size)),
          with: .color(.black.opacity(0.48))
        )
        context.blendMode = .destinationOut
        context.fill(
          Path(ellipseIn: CGRect(origin: .zero, size: size)),
          with: .color(.black)
        )
      }

      Circle()
        .stroke(.white.opacity(0.72), lineWidth: 1)
    }
    .allowsHitTesting(false)
  }
}
