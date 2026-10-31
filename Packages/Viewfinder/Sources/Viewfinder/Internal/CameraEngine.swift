import AVFoundation

/// The session side. Owns the session, the devices, the outputs, both rotation coordinators,
/// the readiness coordinator, in-flight photo delegates keyed by `uniqueID`, Camera Control
/// controls and their delegate, and the interruption and runtime-error observers.
@CaptureActor
final class CameraEngine {
  /// Drains the lane in order until the stream ends.
  func drain(_ commands: AsyncStream<LaneCommand>) async {
    // TODO:
    // for await command in commands {
    //   switch command {
    //   case .start:     discover (pure LensDiscovery.stops(from: facts)), configure in one
    //                    begin/commit transaction, startRunning, reconcile(full: true)
    //   case .stop:      after in-flight photos deliver, stopRunning, publish .stopped
    //   case .reconcile: reconcile(full: false)
    //   case .capturePhoto(let request):   // after any lens swap queued above it
    //     set rotation (capture coordinator) and mirroring on the photo connection, retain a
    //     delegate in inFlight[request.settings.uniqueID], photoOutput.capturePhoto(with:delegate:)
    //   }
    // }
    // Interruption ended or a media-services reset -> restart if needed, reconcile(full: true).
    fatalError("not implemented")
  }

  /// Applies the latest intent. Idempotent: it compares the intent with the last intent it
  /// applied and writes only what changed (everything when `full`), under one
  /// `lockForConfiguration`. A lens change swaps inputs inside begin/commit, carries the
  /// preview angle over, re-prepares the photo output, and clamps every target into the new
  /// ranges. Shutter and ISO priority use `.autoISO` / `.autoExposureDuration` on iOS 27 when the
  /// format supports the combination, and an exposure-target-offset loop otherwise.
  func reconcile(full: Bool) {
    fatalError("not implemented")
  }
}
