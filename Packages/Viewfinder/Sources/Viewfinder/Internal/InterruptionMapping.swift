extension CameraStatus.Interruption {
  /// From `AVCaptureSession.InterruptionReason.rawValue`. An audio-only reason and a missing one
  /// (macOS sends none) are `.other`.
  init(reasonRawValue: Int?) {
    switch reasonRawValue {
    case 1: self = .backgrounded
    case 3: self = .inUseByAnotherApp
    case 4: self = .multitasking
    case 5: self = .systemPressure
    case 6: self = .sensitiveContent
    default: self = .other
    }
  }
}
