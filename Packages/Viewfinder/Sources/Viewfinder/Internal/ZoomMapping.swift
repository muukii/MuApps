/// Display zoom (the Camera app's scale) to and from the connected device's `videoZoomFactor`.
///
/// A lens shows display zoom `displayZoom / crop` at factor 1, so the full-sensor wide camera is
/// 1× at factor 1, the ultra wide 0.5× at factor 1, and a 2× crop of the wide camera reaches its
/// own stop at factor 2.
enum ZoomMapping {
  static func videoZoomFactor(displayZoom: Double, lens: CameraLens) -> Double {
    displayZoom * lens.crop / lens.displayZoom
  }

  static func displayZoom(videoZoomFactor: Double, lens: CameraLens) -> Double {
    videoZoomFactor * lens.displayZoom / lens.crop
  }

  /// The display zoom an intent asks for: its own, else the lens's stop.
  static func target(_ zoom: ZoomFactor?, lens: CameraLens) -> ZoomFactor {
    zoom ?? ZoomFactor(lens.displayZoom)
  }

  /// The factor to write for an intent, inside the device's available range.
  static func deviceFactor(for zoom: ZoomFactor?, lens: CameraLens, deviceRange: ClosedRange<Double>) -> Double {
    videoZoomFactor(displayZoom: target(zoom, lens: lens).rawValue, lens: lens).clamped(to: deviceRange)
  }

  /// The device's zoom range on the display scale.
  static func displayRange(deviceRange: ClosedRange<Double>, lens: CameraLens) -> ClosedRange<ZoomFactor> {
    ZoomFactor(displayZoom(videoZoomFactor: deviceRange.lowerBound, lens: lens))
      ... ZoomFactor(displayZoom(videoZoomFactor: deviceRange.upperBound, lens: lens))
  }
}

extension Comparable {
  func clamped(to range: ClosedRange<Self>) -> Self {
    min(max(self, range.lowerBound), range.upperBound)
  }
}
