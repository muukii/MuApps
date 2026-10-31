/// `ShutterState` composed at read time from its owners: the press machine (which source holds
/// the press), capture (readiness, photos in flight, the capture count), the session status, and
/// the scope's capture gate. Nothing stores a copy that could disagree.
enum ShutterDerivation {
  static func state(
    status: CameraStatus,
    allowsCapture: Bool,
    readiness: ShutterState.Phase,
    owner: PressSource?,
    photosInFlight: Int,
    captureCount: Int
  ) -> ShutterState {
    ShutterState(
      phase: phase(status: status, allowsCapture: allowsCapture, readiness: readiness),
      isPressed: owner != nil,
      photosInFlight: photosInFlight,
      captureCount: captureCount
    )
  }

  /// Readiness only counts while the session runs and the scope allows capture.
  static func phase(status: CameraStatus, allowsCapture: Bool, readiness: ShutterState.Phase) -> ShutterState.Phase {
    guard allowsCapture, case .available(.running) = status else { return .unavailable }
    return readiness
  }
}
