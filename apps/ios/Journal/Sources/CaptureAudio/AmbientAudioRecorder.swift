import AVFoundation
import Foundation

// MARK: - Value

/// A finished ambient-sound recording. The file lives in the temporary
/// directory; the host is responsible for moving/persisting it if it wants to
/// keep it.
public struct AudioRecording: Sendable, Equatable, Codable {
  public var fileURL: URL
  public var duration: TimeInterval
  /// Meter history measured while the audio file was recorded.
  ///
  /// Imported audio and recordings produced by older builds may not have a
  /// waveform, so persistence and rendering must treat this value as optional.
  public var waveform: AudioWaveform?

  public init(
    fileURL: URL,
    duration: TimeInterval,
    waveform: AudioWaveform? = nil
  ) {
    self.fileURL = fileURL
    self.duration = duration
    self.waveform = waveform
  }
}

/// One atomic live-meter update consumed by the recording waveform renderer.
///
/// `samples` is the 48-slot visible window after the newest measurement was
/// appended. `leadingSample` retains the value that just left that window so a
/// time-based renderer can move it offscreen while the newest value enters from
/// the right without discontinuity at a polling boundary.
struct LiveAudioMeterSnapshot: Sendable, Equatable {
  /// The fixed-width rolling window after the latest meter update.
  var samples: [Float]
  /// The sample removed from the leading edge by the latest update.
  var leadingSample: Float
  /// The wall-clock instant associated with the newest sample.
  var newestSampleDate: Date?

  /// The outgoing value, visible window, and incoming value needed for one
  /// continuous one-slot transition.
  var renderingSamples: [Float] {
    [leadingSample] + samples
  }

  /// Creates a silent fixed-width window before recording measurements arrive.
  static func resting(sampleCount: Int) -> Self {
    precondition(sampleCount > 0)
    return Self(
      samples: Array(repeating: 0, count: sampleCount),
      leadingSample: 0,
      newestSampleDate: nil
    )
  }

  func appending(_ sample: Float, at date: Date) -> Self {
    var nextSamples = samples
    let nextLeadingSample = nextSamples.removeFirst()
    nextSamples.append(sample)
    return Self(
      samples: nextSamples,
      leadingSample: nextLeadingSample,
      newestSampleDate: date
    )
  }
}

// MARK: - Permission & Metering Constants

/// Shared metering constants and microphone authorization helpers for Tinycurve.
public enum AmbientAudioRecorder {

  /// Number of amplitude samples kept in the live waveform window (~2.4s at `sampleInterval`).
  public static let sampleCount = 48

  /// Nominal cadence shared by live scrolling and persisted waveform metadata.
  static let sampleInterval: TimeInterval = 0.05

  /// Requests microphone authorization.
  public static func requestPermission() async -> Bool {
    await AVAudioApplication.requestRecordPermission()
  }

  public static var permission: AVAudioApplication.recordPermission {
    AVAudioApplication.shared.recordPermission
  }
}
