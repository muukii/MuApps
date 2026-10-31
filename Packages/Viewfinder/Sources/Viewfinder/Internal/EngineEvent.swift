import AVFoundation

/// What an engine tells its camera, in order, on one stream the camera drains on the main actor.
enum EngineEvent: Sendable {
  case status(CameraStatus)
  case facts(DeviceFacts)
  case readings(DeviceReadings)
  /// Photo readiness, from the simulated engine's timers. The hardware engine's readiness
  /// arrives through its coordinator's delegate, which already runs on the main queue.
  case readiness(ShutterState.Phase)
  case readinessTracker(any ReadinessTracking)
  case preview(PreviewContent?)
  case hardwareControls(HardwareControlsAppearance)
  case failure(CameraFailure)
  /// The subject moved after a focus tap; the camera returns to continuous focus at the center.
  case subjectAreaChanged
  /// Camera Control changed a parameter. The camera adopts it as intent.
  case adopt(IntentAdoption)
}

enum IntentAdoption: Sendable, Hashable {
  /// Asked for, not applied: the camera selects it the normal way.
  case lens(CameraLens.ID)
  /// The switch to `requested` failed and the connection stayed on `connected`. The camera
  /// selects `connected` the normal way, if its intent still names `requested`.
  case lensSwitchFailed(requested: CameraLens.ID, connected: CameraLens.ID)
  /// Already applied on the session queue: the camera adopts it without a reconcile.
  case exposure(ExposureProgram)
  case whiteBalance(DeviceIntent.WhiteBalance)
  case focus(DeviceIntent.Focus)
  /// A system slider wrote the device itself. The camera adopts the value without a reconcile,
  /// and the engine's applied intent takes it, so no reconcile writes it back.
  case zoom(ZoomFactor)
  case bias(ExposureBias)
}

/// What the preview shows: the session's video for a connected device, or the test pattern.
///
/// `@unchecked Sendable`: the main actor only hands the session and device to
/// `AVCaptureVideoPreviewLayer` and `AVCaptureDevice.RotationCoordinator`, AVCam's own pattern,
/// and never mutates either; every mutation stays on the session queue.
enum PreviewContent: @unchecked Sendable, Equatable {
  case video(session: AVCaptureSession, device: AVCaptureDevice)
  case testPattern

  static func == (lhs: PreviewContent, rhs: PreviewContent) -> Bool {
    switch (lhs, rhs) {
    case (.video(let session, let device), .video(let otherSession, let otherDevice)):
      session === otherSession && device === otherDevice
    case (.testPattern, .testPattern):
      true
    case (.video, .testPattern), (.testPattern, .video):
      false
    }
  }
}

/// The main-actor half of readiness: a press registers its request here synchronously, so a
/// second touch already queued on the main actor sees the shutter busy before any hop.
protocol ReadinessTracking: Sendable {
  @MainActor func startTracking(_ request: PhotoRequest)
  /// Called when the request never reached the photo output.
  @MainActor func stopTracking(uniqueID: Int64)
}
