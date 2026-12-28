import SwiftUI

/// How the light changes at the outline of the pane. Under trial: one of these
/// is to become the look, and the choice goes away.
nonisolated enum SkyLightGlass: Int, CaseIterable, Identifiable {
  case off
  /// The rim shows the light from farther inside, as a lens does.
  case lens
  /// Light runs around inside the rim to the dark side.
  case wrap
  /// The wrap, with a fine line of light on the edge.
  case polished

  static let storageKey = "skyLightGlass"

  var id: Self { self }

  var title: String {
    switch self {
    case .off: "Off"
    case .lens: "A"
    case .wrap: "B"
    case .polished: "C"
    }
  }
}

#if DEBUG
/// Switches between the trials while the light is in view.
struct SkyLightGlassPicker: View {

  @AppStorage(SkyLightGlass.storageKey) private var glass = SkyLightGlass.off

  var body: some View {
    Picker("Glass", selection: $glass) {
      ForEach(SkyLightGlass.allCases) { Text(verbatim: $0.title).tag($0) }
    }
    .pickerStyle(.segmented)
  }
}
#endif
