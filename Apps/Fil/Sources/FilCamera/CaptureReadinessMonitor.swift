@preconcurrency import AVFoundation

/// Relays the photo output's capture readiness to the main actor so the
/// shutter can reflect it.
@MainActor
final class CaptureReadinessMonitor: NSObject, AVCapturePhotoOutputReadinessCoordinatorDelegate {

  private let onChange: @MainActor (AVCapturePhotoOutput.CaptureReadiness) -> Void

  init(onChange: @escaping @MainActor (AVCapturePhotoOutput.CaptureReadiness) -> Void) {
    self.onChange = onChange
  }

  nonisolated func readinessCoordinator(
    _ coordinator: AVCapturePhotoOutputReadinessCoordinator,
    captureReadinessDidChange captureReadiness: AVCapturePhotoOutput.CaptureReadiness
  ) {
    // The coordinator delivers every callback on the main queue.
    MainActor.assumeIsolated {
      onChange(captureReadiness)
    }
  }
}
