//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

@preconcurrency import AVFoundation
import Camera
import CoreGraphics
import Foundation
import Observation

/// One finished hold of the shutter, ready to open in the editor.
struct CameraRecording: Identifiable {

  let clip: VideoClip
  let thumbnail: CGImage?

  var id: VideoClip.ID { clip.id }
}

/// Original uses the native preview. Rec.709 has an active monitor but no Look.
enum CameraPreviewSelection: Codable, Hashable {
  case original
  case rec709
  case look(LUT.ID)
}

/// Drives Färg's hold-to-record camera.
///
/// Recording runs only while the shutter is held, and each hold becomes one
/// clip. Every clip is saved to Photos as it finishes, so the editor batch
/// built from ``recordings`` never holds the only copy of the footage.
@MainActor
@Observable
final class CameraCaptureModel {

  /// Nil keeps the native camera preview and releases the custom frame reader.
  private(set) var monitor: CameraMonitor?

  private let defaults: UserDefaults
  private static let selectionKey = "camera.previewSelection"

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  var previewSelection: CameraPreviewSelection {
    guard let monitor else { return .original }
    if let look = monitor.look { return .look(look.id) }
    return .rec709
  }

  /// Resolve the saved ID against the current library and recording profile.
  func restorePreview(profile: VideoRecordingProfile, library: LUTLibrary) {
    guard let data = defaults.data(forKey: Self.selectionKey),
      let selection = try? JSONDecoder().decode(CameraPreviewSelection.self, from: data)
    else {
      monitor = nil
      return
    }
    applyPreview(selection, profile: profile, library: library)
  }

  func selectPreview(
    _ selection: CameraPreviewSelection, profile: VideoRecordingProfile, library: LUTLibrary
  ) {
    guard selection != previewSelection else { return }
    applyPreview(selection, profile: profile, library: library)
    if monitor != nil {
      defaults.set(try? JSONEncoder().encode(selection), forKey: Self.selectionKey)
    }
  }

  private func applyPreview(
    _ selection: CameraPreviewSelection, profile: VideoRecordingProfile, library: LUTLibrary
  ) {
    let lookID: LUT.ID?
    switch selection {
    case .original:
      stopMonitoring()
      return
    case .rec709:
      lookID = nil
    case .look(let id):
      lookID = id
    }
    do {
      monitor = try CameraMonitor(profile: profile, lookID: lookID, library: library)
    } catch {
      stopMonitoring(error: error)
    }
  }

  func stopMonitoring(error: (any Error)? = nil) {
    monitor = nil
    defaults.removeObject(forKey: Self.selectionKey)
    if let error { alertMessage = error.localizedDescription }
  }

  /// Clips recorded in this camera session, in recording order.
  private(set) var recordings: [CameraRecording] = []

  /// Clips that finished recording but are not in ``recordings`` yet. The
  /// camera returns to idle before a clip is inspected, so the editor batch
  /// must wait for these.
  private(set) var pendingRecordingCount = 0

  /// Why the latest recording could not be kept or saved to Photos.
  var alertMessage: String?

  /// A denied Photos permission fails every save the same way; one alert per
  /// camera session is enough.
  @ObservationIgnored
  private var hasReportedPhotoLibraryFailure = false

  func keep(_ video: Video) async {
    pendingRecordingCount += 1
    defer { pendingRecordingCount -= 1 }

    let file = video.file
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
      lutInputColorSpace: video.profile.videoInputColorSpace
    )
    recordings.append(CameraRecording(clip: clip, thumbnail: inspection.2))
  }

  /// Saves the original footage while the cached file is still retained by
  /// this task.
  private func saveToPhotoLibrary(_ file: CapturedFile) {
    Task {
      defer { withExtendedLifetime(file) {} }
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

extension VideoRecordingProfile {
  var videoInputColorSpace: ColorSpaceDescriptor? {
    switch self {
    case .appleLog2: .Apple.appleLog2WideGamut
    case .appleLog: .Apple.appleLogBT2020
    case .standard: nil
    }
  }
}
