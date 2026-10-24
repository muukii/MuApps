//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import Observation

/// One finished hold of the shutter, ready to open in the editor.
struct CameraRecording: Identifiable {

  let clip: VideoClip
  let thumbnail: CGImage?

  var id: VideoClip.ID { clip.id }
}

/// Drives Färg's hold-to-record camera.
///
/// Recording runs only while the shutter is held, and each hold becomes one
/// clip. Every clip is saved to Photos as it finishes, so the editor batch
/// built from ``recordings`` never holds the only copy of the footage.
@MainActor
@Observable
final class CameraCaptureModel {

  /// Whether the camera can record, and why not.
  enum Status {
    case preparing
    case ready(CameraRecordingProfile)
    case cameraAccessDenied
    case cameraUnavailable(message: String)
  }

  /// What the shutter is doing.
  enum ShutterState: Equatable {
    case idle
    case recording(startedAt: Date)
    /// The released recording is being finalized; presses wait until it ends.
    case finishing
  }

  private(set) var status: Status = .preparing
  private(set) var shutterState: ShutterState = .idle

  /// Clips recorded in this camera session, in recording order.
  private(set) var recordings: [CameraRecording] = []

  /// Why the latest recording could not be kept or saved to Photos.
  var alertMessage: String?

  @ObservationIgnored
  let recorder = CameraRecorder()

  /// The pending start, which a release must wait for so it never reaches the
  /// recorder before the recording it stops.
  @ObservationIgnored
  private var recordingStart: Task<Void, Never>?

  /// A denied Photos permission fails every save the same way; one alert per
  /// camera session is enough.
  @ObservationIgnored
  private var hasReportedPhotoLibraryFailure = false

  var isRecording: Bool {
    switch shutterState {
    case .recording:
      true
    case .idle, .finishing:
      false
    }
  }

  /// Whether no clip is recording or finishing, so the camera can close or
  /// hand its clips to the editor.
  var isShutterIdle: Bool {
    switch shutterState {
    case .idle:
      true
    case .recording, .finishing:
      false
    }
  }

  /// Requests camera and microphone access, then starts the live feed.
  ///
  /// Recording proceeds without audio when only microphone access is denied.
  func start() async {
    guard case .preparing = status else { return }

    guard await AVCaptureDevice.requestAccess(for: .video) else {
      status = .cameraAccessDenied
      return
    }
    let includesAudio = await AVCaptureDevice.requestAccess(for: .audio)

    do {
      let profile = try await recorder.configure(includesAudio: includesAudio)
      await recorder.startRunning()
      status = .ready(profile)
    } catch {
      status = .cameraUnavailable(message: error.localizedDescription)
    }
  }

  /// Releases the camera and microphone when the camera closes.
  func stop() async {
    await recorder.stopRunning()
    // The capture session switched the shared audio session to recording.
    VideoPlaybackAudioSessionPolicy.configureForMixedPlayback()
  }

  /// Starts a clip when the shutter goes down.
  func pressShutter() {
    guard case .ready = status, case .idle = shutterState else { return }
    shutterState = .recording(startedAt: .now)
    recordingStart = Task { [recorder] in
      do {
        try await recorder.startRecording()
      } catch {
        shutterState = .idle
        alertMessage = String(
          localized: "The clip couldn't be recorded. \(error.localizedDescription)",
          comment: "Camera recording failure. The variable is the system error description."
        )
      }
    }
  }

  /// Finishes the clip when the shutter comes up.
  func releaseShutter() {
    guard case .ready(let profile) = status, isRecording else { return }
    shutterState = .finishing

    let recordingStart = recordingStart
    self.recordingStart = nil
    Task {
      await recordingStart?.value
      do {
        if let file = try await recorder.stopRecording() {
          await keep(file, profile: profile)
        }
      } catch {
        alertMessage = String(
          localized: "The clip couldn't be recorded. \(error.localizedDescription)",
          comment: "Camera recording failure. The variable is the system error description."
        )
      }
      shutterState = .idle
    }
  }

  /// Lets VoiceOver, which can't hold the shutter, start and stop a clip.
  func toggleShutter() {
    if isRecording {
      releaseShutter()
    } else {
      pressShutter()
    }
  }

  // MARK: - Private

  private func keep(
    _ file: CameraRecordingFile,
    profile: CameraRecordingProfile
  ) async {
    saveToPhotoLibrary(file)

    let source = VideoSource(cameraRecording: file)
    async let colorInfo = VideoColorInfo.resolve(from: source.asset)
    async let inferredSourceColorSpace = try? VideoColorSpaceInference.infer(
      from: source.asset
    )
    async let thumbnail = try? source.loadThumbnail(
      size: CGSize(width: 216, height: 156)
    )
    let inspection = await (colorInfo, inferredSourceColorSpace, thumbnail)

    let clip = VideoClip(
      source: source,
      displayName: Date.now.formatted(date: .abbreviated, time: .standard),
      colorInfo: inspection.0,
      inferredSourceColorSpace: inspection.1,
      lutInputColorSpace: profile.videoInputColorSpace
    )
    recordings.append(CameraRecording(clip: clip, thumbnail: inspection.2))
  }

  /// Saves the original footage while the cached file is still retained by
  /// this task.
  private func saveToPhotoLibrary(_ file: CameraRecordingFile) {
    Task {
      do {
        try await PhotoLibrarySaver.save(videoAt: file.url)
      } catch {
        guard hasReportedPhotoLibraryFailure == false else { return }
        hasReportedPhotoLibraryFailure = true
        alertMessage = String(
          localized:
            "Your clips couldn't be saved to Photos, but you can still edit them now. \(error.localizedDescription)",
          comment:
            "Camera save-to-Photos failure. The variable is the system error description."
        )
      }
    }
  }
}
