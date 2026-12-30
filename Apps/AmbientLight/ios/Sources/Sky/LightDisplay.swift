import SwiftUI

/// The whole display that the light fills, and the edges it reserves.
nonisolated struct LightDisplay: Equatable {
  let size: CGSize
  let safeAreaInsets: EdgeInsets
}

extension LightDisplay {
  /// Extends the safe area that `geometry` measures to the edges of the display.
  init(_ geometry: GeometryProxy) {
    let insets = geometry.safeAreaInsets
    self.init(
      size: CGSize(
        width: geometry.size.width + insets.leading + insets.trailing,
        height: geometry.size.height + insets.top + insets.bottom
      ),
      safeAreaInsets: insets
    )
  }
}
