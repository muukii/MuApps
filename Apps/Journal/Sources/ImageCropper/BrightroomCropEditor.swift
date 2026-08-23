#if os(iOS)
  import BrightroomEngine
  import BrightroomParametric
  import BrightroomUI
  import CoreGraphics
  import CoreImage
  import SwiftUI
  import UIKit

  /// Owns the Brightroom document that authors and renders one square crop.
  ///
  /// This owner is deliberately concrete and session-scoped: there is one real
  /// implementation, and recreating an `EditingStack` during SwiftUI updates
  /// would discard the UIKit crop surface's pan and zoom state.
  ///
  /// Mount at most one `ImageCropEditor` for a session at a time. Brightroom's
  /// retained crop document defines one hosted `CropView` as its active writer.
  @MainActor
  final class BrightroomCropDocument {

    let editingStack: EditingStack
    let cropView: SwiftUICropView
    let applyAction: SwiftUICropView.ApplyAction

    private var hasReceivedValidCrop = false
    private let loadingGate: BrightroomCropLoadingGate
    private let snapshotRelay: BrightroomCropSnapshotRelay

    init(sourceImage: CGImage) {
      let editingStack = EditingStack(
        imageProvider: ImageProvider(
          // Preserve Tinycurve's explicit no-orientation-normalization contract.
          // The session already decoded the raw pixel raster without applying
          // EXIF metadata, so Brightroom must receive that raster as upright.
          image: UIImage(cgImage: sourceImage, scale: 1, orientation: .up)
        ),
        cropModifier: .init { _, crop, imageSize, completion in
          // Seed the document itself with the same square constraint as the UI.
          // This also makes a render deterministic before a test mounts a view;
          // the crop remains owned by EditingStack rather than by an app-side
          // fallback renderer.
          completion(
            .init(
              id: crop.id,
              isEnabled: crop.isEnabled,
              displayCropRect: CropGeometry.cropRect(
                toFitAspectRatio: .square,
                in: imageSize
              ),
              imageSize: imageSize,
              rotation: crop.rotation,
              straighten: crop.straightenRadians
            )
          )
        }
      )
      let applyAction = SwiftUICropView.ApplyAction()
      let loadingGate = BrightroomCropLoadingGate()
      let snapshotRelay = BrightroomCropSnapshotRelay()

      self.editingStack = editingStack
      self.applyAction = applyAction
      self.loadingGate = loadingGate
      self.snapshotRelay = snapshotRelay

      // SwiftUICropView's public initializer creates a private CropViewDocument.
      // Retain this constructed value with the session instead of rebuilding it
      // from a SwiftUI body, or layout/model updates would replace that document
      // and lose the active pan and zoom state.
      self.cropView = SwiftUICropView(
        editingStack: editingStack,
        isGuideInteractionEnabled: false,
        contentInset: .zero,
        cropInsideOverlay: { _ in
          CircularCropOverlay()
        },
        cropOutsideOverlay: { _ in
          Color.black.opacity(0.55)
        },
        stateHandler: { [weak snapshotRelay] snapshot in
          snapshotRelay?.receive(snapshot)
        }
      )
      .croppingAspectRatio(.square)
      .registerApplyAction(applyAction)

      // The session is the preparation owner. SwiftUICropView's onAppear start
      // is idempotent, while this start also supports render-only focused tests.
      editingStack.start { [weak loadingGate] in
        loadingGate?.finishLoading()
      }
    }

    /// Connects Brightroom's stable crop document to its app-owned session.
    func bind(to session: ImageCropSession) {
      snapshotRelay.session = session
    }

    /// Validates a live Brightroom crop and reports the first renderable snapshot.
    ///
    /// Brightroom exposes `cropExtent` in the same y-down, top-left pixel
    /// coordinate space. Rotation and straighten remain unavailable in the
    /// current UI contract, so readiness accepts only the configured zero-value
    /// state even though EditingStack's exporter could render those operations.
    func receive(_ snapshot: SwiftUICropView.StateSnapshot) -> Bool {
      guard
        snapshot.preferredAspectRatio == .square,
        let crop = snapshot.proposedCrop,
        crop.rotation == .angle_0,
        crop.adjustmentAngle == .zero
      else {
        return false
      }

      let extent = crop.cropExtent.standardized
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

      guard hasReceivedValidCrop == false else { return false }

      hasReceivedValidCrop = true
      return true
    }

    /// Commits the live viewport and renders the resulting EditingStack document.
    ///
    /// The renderer is created only after the Apply action updates the shared
    /// document. Tinycurve therefore never reinterprets a copied crop extent in
    /// a second rendering implementation.
    func renderCurrentImage(maximumPixelLength: Int) async throws -> CGImage {
      await loadingGate.waitUntilLoaded()
      applyAction()
      let renderer = try editingStack.makeRenderer()
      let rendered = try await renderer.render(
        options: .init(
          // Crop semantics are evaluated first in EditingStack's parametric
          // document; this output option then bounds the materialized bitmap.
          // The app-side processor still enforces the exact size for small input.
          resolution: .resize(maxPixelSize: CGFloat(maximumPixelLength)),
          workingFormat: .BGRA8,
          workingColorSpace:
            CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB(),
          output: .memory
        )
      )
      return try rendered.cgImage
    }
  }

  /// Allows render-only callers to await EditingStack's asynchronous preparation.
  @MainActor
  private final class BrightroomCropLoadingGate {

    private var isLoaded = false
    private var continuations: [CheckedContinuation<Void, Never>] = []

    func finishLoading() {
      guard isLoaded == false else { return }

      isLoaded = true
      let pendingContinuations = continuations
      continuations.removeAll()
      for continuation in pendingContinuations {
        continuation.resume()
      }
    }

    func waitUntilLoaded() async {
      guard isLoaded == false else { return }

      await withCheckedContinuation { continuation in
        continuations.append(continuation)
      }
    }
  }

  /// Weakly forwards snapshots without creating a session/document retain cycle.
  @MainActor
  private final class BrightroomCropSnapshotRelay {

    weak var session: ImageCropSession?

    func receive(_ snapshot: SwiftUICropView.StateSnapshot) {
      session?.receiveBrightroomSnapshot(snapshot)
    }
  }

  extension ImageCropSession {

    func receiveBrightroomSnapshot(_ snapshot: SwiftUICropView.StateSnapshot) {
      guard brightroomDocument.receive(snapshot) else { return }

      // SwiftUICropView may synchronously publish its snapshot from
      // make/updateUIView. Defer the observable readiness change so SwiftUI is
      // never asked to publish model changes from inside a view update.
      Task { @MainActor [weak self] in
        await Task.yield()
        self?.markBrightroomEditorReady()
      }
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

        session.brightroomDocument.cropView
          .frame(width: viewportLength, height: viewportLength)
          .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
          // Preserve the hosted UIScrollView as an accessibility child. The v5
          // low-level API does not yet expose a programmatic zoom action, so an
          // adjustable VoiceOver zoom control remains a pre-release follow-up.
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
#endif
