import CoreGraphics

/// A physical back camera.
public enum BackCamera: Hashable, Sendable {
  case ultraWide
  case wide
  case telephoto
}

/// A one-tap lens choice: a physical camera, optionally center-cropped.
///
/// Fil connects the chosen physical camera itself instead of zooming a
/// virtual multi-camera device. Apple ProRAW at the main camera's full 48 MP
/// is only available from the physical wide camera, and a RAW photo should
/// come from the lens that was picked, never from a cropped fallback lens.
public struct LensStop: Hashable, Sendable {

  public let camera: BackCamera
  /// The zoom applied on `camera`: 1 for its native field of view, 2 for the
  /// main camera's center crop.
  public let cameraZoomFactor: CGFloat
  /// The zoom on the system Camera app's scale, where the main camera is 1×.
  public let displayZoomFactor: CGFloat

  public init(camera: BackCamera, cameraZoomFactor: CGFloat, displayZoomFactor: CGFloat) {
    self.camera = camera
    self.cameraZoomFactor = cameraZoomFactor
    self.displayZoomFactor = displayZoomFactor
  }

  /// A crop only covers the sensor area of the standard photo size.
  var isCrop: Bool {
    cameraZoomFactor > 1
  }
}

extension LensStop {

  /// Derives the lens stops for the back cameras.
  ///
  /// Each physical camera contributes one stop at its native field of view,
  /// placed on the display scale by the virtual device zoom factor at which
  /// it takes over. When the main camera has a 48 MP sensor, a 2× stop is
  /// added, as in the system Camera app, because its center crop still
  /// delivers a full 12 MP photo — unless another camera already covers that
  /// range.
  ///
  /// - Parameters:
  ///   - cameras: Each physical camera with the virtual device zoom factor at
  ///     which it takes over: 1 for the widest camera, then the virtual
  ///     device's switch-over factors.
  ///   - displayZoomFactorMultiplier: The ratio that converts the virtual
  ///     device's zoom factor to the system Camera app's display scale.
  ///   - offersMainCameraCrop: Whether the main camera can deliver a 12 MP
  ///     crop at 2×.
  static func stops(
    cameras: [(camera: BackCamera, takeOverVideoZoomFactor: CGFloat)],
    displayZoomFactorMultiplier: CGFloat,
    offersMainCameraCrop: Bool
  ) -> [LensStop] {

    var stops = cameras.map { camera, takeOverVideoZoomFactor in
      LensStop(
        camera: camera,
        cameraZoomFactor: 1,
        displayZoomFactor: takeOverVideoZoomFactor * displayZoomFactorMultiplier
      )
    }

    if offersMainCameraCrop, let main = stops.first(where: { $0.camera == .wide }) {
      let cropDisplayZoomFactor = main.displayZoomFactor * 2
      let isCropCoveredByAnotherCamera = stops.contains {
        $0.displayZoomFactor > main.displayZoomFactor + factorTolerance
          && $0.displayZoomFactor <= cropDisplayZoomFactor + factorTolerance
      }
      if !isCropCoveredByAnotherCamera {
        stops.append(
          LensStop(camera: .wide, cameraZoomFactor: 2, displayZoomFactor: cropDisplayZoomFactor)
        )
      }
    }

    return stops.sorted { $0.displayZoomFactor < $1.displayZoomFactor }
  }

  /// Switch-over factors are reported as floating-point values, so display
  /// factors closer than this are treated as the same zoom.
  private static let factorTolerance: CGFloat = 0.01
}
