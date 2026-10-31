import Foundation

public enum CameraStatus: Sendable, Hashable {
  /// The camera can run. The associated value says what the session is doing now.
  case available(Session)
  /// Camera access is denied or restricted. Offer a path to Settings.
  case accessDenied
  /// No usable camera, or configuration failed. Terminal for this `Camera`.
  case unavailable(UnavailableReason)

  public enum Session: Sendable, Hashable {
    /// No `.camera(_:)` scope is running this camera.
    case stopped
    /// Authorizing, discovering devices, and configuring.
    case starting
    case running
    /// The system paused the session. It resumes on its own, and the camera then re-applies its
    /// whole device intent (lens, exposure, focus, white balance), because another app may have
    /// used the camera meanwhile.
    case interrupted(Interruption)
  }

  public enum Interruption: Sendable, Hashable {
    case backgrounded
    case inUseByAnotherApp
    case multitasking
    case systemPressure
    case sensitiveContent
    case other
  }

  public enum UnavailableReason: Sendable, Hashable {
    case noCamera
    case configurationFailed(String)
  }
}

/// A failure that doesn't end the session. Bind it to an alert with `.alert(item:)` or
/// `.alert(isPresented:)` and set `camera.failure = nil` to dismiss.
public struct CameraFailure: Error, Sendable, Hashable, Identifiable {
  public enum Kind: Sendable, Hashable {
    case photoCapture
    case lensSwitch
    case deviceConfiguration
  }

  public let id: UUID
  public let kind: Kind
  public let message: String

  public init(kind: Kind, message: String) {
    self.id = UUID()
    self.kind = kind
    self.message = message
  }
}
