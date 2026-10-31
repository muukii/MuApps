import SwiftUI

/// The live video, and nothing else the library draws.
///
/// An `AVCaptureVideoPreviewLayer` (UIKit `layerClass` on iOS, a sublayer synced in `layout()` on
/// macOS). The library owns what every app copied by hand: the layer attaches only once the
/// session is configured, so the horizon-level rotation applies from the first frame; the preview
/// `RotationCoordinator` is rebuilt per connected device with its KVO hopping to the main actor;
/// the angle is carried onto the new connection inside the input-swap transaction, so a lens
/// switch or flip never flashes sideways; and front-camera mirroring follows `Mirroring`.
///
/// `overlay` is laid out in the preview's own coordinate space and receives a proxy for
/// converting between view points and device points.
///
/// It shows the camera of the nearest `.camera` scope above it.
public struct CameraPreview<Overlay: View>: View {
  @Environment(Camera.self) private var camera: Camera?
  private let contentMode: ContentMode
  private let overlay: (CameraPreviewProxy) -> Overlay

  public init(contentMode: ContentMode = .fit, @ViewBuilder overlay: @escaping (CameraPreviewProxy) -> Overlay) {
    self.contentMode = contentMode
    self.overlay = overlay
  }

  public var body: some View {
    // TODO: guard let camera else { reportMissingScope("CameraPreview"); black view }
    //   PreviewLayerView(source: camera.previewSource, contentMode:) with
    //   .overlay { GeometryReader-free: the representable reports its layer to a proxy, then
    //   overlay(proxy) }. Under CameraSource.simulated the view shows the test pattern.
    Color.black
  }
}

extension CameraPreview where Overlay == EmptyView {
  public init(contentMode: ContentMode = .fit) {
    self.init(contentMode: contentMode) { _ in EmptyView() }
  }
}

/// Converts between the preview's view points and the device's normalized points, accounting
/// for gravity, rotation, and mirroring. Only valid inside `CameraPreview`'s overlay.
@MainActor
public struct CameraPreviewProxy {
  /// The preview's size.
  public let size: CGSize
  /// Where the video actually is, in the preview's coordinates. Letterboxed under `.fit`,
  /// larger than `size` under `.fill`.
  public let videoRect: CGRect

  /// `nil` outside the visible video, so a tap on a letterbox bar doesn't focus.
  public func devicePoint(from viewPoint: CGPoint) -> DevicePoint? {
    // TODO: previewLayer.captureDevicePointConverted(fromLayerPoint:), rejecting points
    // outside videoRect.
    fatalError("not implemented")
  }

  public func viewPoint(from devicePoint: DevicePoint) -> CGPoint {
    // TODO: previewLayer.layerPointConverted(fromCaptureDevicePoint:)
    fatalError("not implemented")
  }
}
