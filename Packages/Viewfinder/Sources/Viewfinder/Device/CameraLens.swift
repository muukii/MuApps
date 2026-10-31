import Foundation

public enum CameraPosition: Sendable, Hashable {
  case back
  case front
  /// The system default device: built-in and external cameras on macOS, Continuity Camera.
  case unspecified

  /// Swaps front and back. `.unspecified` stays as it is.
  public mutating func flip() {
    switch self {
    case .back: self = .front
    case .front: self = .back
    case .unspecified: break
    }
  }
}

/// One selectable camera, labeled the way the Camera app labels it.
///
/// A lens is a physical camera or a center crop of one (Fil's 2× of a 48 MP main camera). The
/// library never connects a virtual multi-camera device. It reads one only to place the physical
/// cameras on the Camera app's zoom scale with `displayVideoZoomFactorMultiplier`, because full
/// resolution ProRAW comes only from the physical camera and a RAW must come from the lens the
/// person picked.
public struct CameraLens: Sendable, Hashable, Identifiable {
  public enum Kind: Sendable, Hashable {
    case ultraWide
    case wide
    case telephoto
    case external
  }

  public let id: String
  /// The `AVCaptureDevice.uniqueID` of the physical camera. Equal to `id` except for a crop,
  /// which shares its camera with the full-sensor lens.
  let deviceID: String
  public let position: CameraPosition
  public let kind: Kind
  /// 1 for the full sensor, 2 for a center crop of the same camera.
  public let crop: Double
  /// Zoom on the Camera app's scale: 0.5, 1, 2, 5.
  public let displayZoom: Double

  public init(id: String, position: CameraPosition, kind: Kind, crop: Double = 1, displayZoom: Double) {
    self.init(id: id, deviceID: id, position: position, kind: kind, crop: crop, displayZoom: displayZoom)
  }

  init(id: String, deviceID: String, position: CameraPosition, kind: Kind, crop: Double, displayZoom: Double) {
    self.id = id
    self.deviceID = deviceID
    self.position = position
    self.kind = kind
    self.crop = crop
    self.displayZoom = displayZoom
  }

  /// "0.5×", "1×", "2×", "5×".
  public var label: String {
    ZoomFactor(displayZoom).formatted()
  }
}

/// Which lenses a camera offers at each position.
public struct LensSelection: Sendable, Hashable {
  let includesEveryPhysicalCamera: Bool
  let includesCrops: Bool

  /// The wide camera at each position. Journal and Farg.
  public static let wide = LensSelection(includesEveryPhysicalCamera: false, includesCrops: false)

  /// Every physical camera, plus a 2× crop of a 40 MP or larger main camera when no physical
  /// camera already sits at 2×. Fil.
  public static func physical(includingCrops: Bool = true) -> LensSelection {
    LensSelection(includesEveryPhysicalCamera: true, includesCrops: includingCrops)
  }
}

/// A point in the capture device's normalized space: (0, 0) is the top left of the unrotated
/// sensor and (1, 1) the bottom right. Only `CameraPreviewProxy` converts between this and view
/// points, so a view point can't reach the device by accident.
public struct DevicePoint: Sendable, Hashable {
  public var x: Double
  public var y: Double

  public static let center = DevicePoint(x: 0.5, y: 0.5)

  public init(x: Double, y: Double) {
    self.x = x
    self.y = y
  }
}

public enum Mirroring: Sendable, Hashable {
  /// Front-camera captures are mirrored like the preview, so what you see is what you save.
  case matchesPreview
  /// Captures keep the sensor's orientation. Only the preview is mirrored.
  case unmirrored
}
