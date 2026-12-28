import Foundation

/// How the borders between colors move over their slow sway.
///
/// Two candidates are being compared. Only debug builds can switch between them.
nonisolated enum SkyLightMotion: String, CaseIterable, Identifiable {

  static let storageKey = "skyLightMotion"

  /// Candidate A: small ripples and a tide like a calm breath.
  case ripples
  /// Candidate B: broad lobes that stretch and draw back like a thick liquid.
  case viscous

  var id: Self { self }

  /// The value the shader expects.
  var shaderValue: Float {
    switch self {
    case .ripples: 0
    case .viscous: 1
    }
  }
}
