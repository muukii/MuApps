import SwiftUI

/// The two ways the light can lie on the display.
nonisolated enum SkyLightForm: String, CaseIterable, Identifiable {
  /// One soft border between light and shadow crosses the display.
  case edge
  /// Light enters from the sides of the display that face it.
  case sides

  static let storageKey = "skyLightForm"

  var id: Self { self }

  var title: LocalizedStringResource {
    switch self {
    case .edge: "Border"
    case .sides: "Sides"
    }
  }

  /// Which form `SkyLightRenderer` runs.
  var hasLitSides: Bool {
    switch self {
    case .edge: false
    case .sides: true
    }
  }

  var shaderFunction: ShaderFunction {
    switch self {
    case .edge: ShaderLibrary.skyLightEdge
    case .sides: ShaderLibrary.skyLightSides
    }
  }
}
