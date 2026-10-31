import AVFoundation

/// Camera authorization, callable with no session.
///
/// Journal's onboarding primes permission here. A `.camera(_:)` scope calls the same `request`
/// when it starts, so a capture screen never has to.
public enum CameraAuthorization {
  public enum Status: Sendable, Hashable {
    case notDetermined
    case authorized
    case denied
    case restricted
  }

  public static var status: Status {
    fatalError("not implemented")
  }

  /// Prompts only while the status is `.notDetermined`. Otherwise returns the current status
  /// without showing UI.
  public static func request() async -> Status {
    fatalError("not implemented")
  }
}
