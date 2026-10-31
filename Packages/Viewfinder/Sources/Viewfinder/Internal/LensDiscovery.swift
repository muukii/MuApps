/// One physical camera as plain values, read from AVFoundation at discovery. The policy below
/// never sees an `AVCaptureDevice`, so the Camera-app labels and crop rules are unit-tested on
/// the Mac with literal facts for every iPhone model.
struct PhysicalCameraFacts: Sendable, Hashable {
  let id: String
  let position: CameraPosition
  let kind: CameraLens.Kind
  /// Where this camera starts on the virtual device's zoom scale (`virtualDeviceSwitchOverVideoZoomFactors`).
  let switchOverZoom: Double
  /// `displayVideoZoomFactorMultiplier` of the virtual device that contains it.
  let displayMultiplier: Double
  let largestPhotoMegapixels: Double
}

enum LensDiscovery {
  /// Fil's rules: display zoom = switch-over zoom x multiplier; a 2x crop of a 40 MP+ main
  /// camera when no physical camera sits at 2x.
  static func lenses(from facts: [PhysicalCameraFacts], selection: LensSelection) -> [CameraLens] {
    fatalError("not implemented")
  }
}
