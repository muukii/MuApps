import SwiftUI

/// The outline that holds the light.
nonisolated enum SkyLightFrame: String, CaseIterable, Identifiable {
  /// The light fills the display to its edges.
  case fullScreen
  /// The light fills one large capsule, and the display around it is black.
  case capsule

  static let storageKey = "skyLightFrame"

  var id: Self { self }

  var title: LocalizedStringResource {
    switch self {
    case .fullScreen: "Full Screen"
    case .capsule: "Capsule"
    }
  }

  /// The size of the light, centered on a display of `size`.
  ///
  /// The capsule stands, except on a display wide enough for it to lie down. It
  /// keeps clear of the safe area by the same distance on opposite sides, so it
  /// stays centered next to a camera cutout.
  func lightSize(in size: CGSize, safeAreaInsets: EdgeInsets) -> CGSize {
    switch self {
    case .fullScreen:
      return size
    case .capsule:
      let margin = 16.0
      let width = size.width - 2 * max(safeAreaInsets.leading, safeAreaInsets.trailing, margin)
      let height = size.height - 2 * max(safeAreaInsets.top, safeAreaInsets.bottom, margin)
      let lies = width >= height * 1.5
      return CGSize(width: lies ? width : min(width, height * 0.66), height: height)
    }
  }
}
