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

enum CameraCaptureMode {
  case video
  case photo
}

/// Drives Färg's camera.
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

  private let saveVideo: @MainActor (URL) async throws -> Void
  private let savePhoto: @MainActor (Data) async throws -> Void

  init(
    defaults: UserDefaults = .standard,
    saveVideo: @escaping @MainActor (URL) async throws -> Void = PhotoLibrarySaver.save,
    savePhoto: @escaping @MainActor (Data) async throws -> Void = PhotoLibrarySaver.savePhoto
  ) {
    self.defaults = defaults
    self.saveVideo = saveVideo
    self.savePhoto = savePhoto
  }

  var previewSelection: CameraPreviewSelection {
    guard let monitor else { return .original }
    if let look = monitor.look { return .look(look.id) }
    return .rec709
  }

  @ObservationIgnored private(set) var needsPreviewRefresh = false

  /// Linked folders can change mid-take. Finish the clip with its original grade.
  func refreshPreview(profile: VideoRecordingProfile, library: LUTLibrary, state: RecordingState) {
    switch state {
    case .idle:
      restorePreview(profile: profile, library: library)
    case .recording, .finishing:
      needsPreviewRefresh = true
    }
  }

  /// Resolve the saved ID against the current library and recording profile.
  func restorePreview(profile: VideoRecordingProfile, library: LUTLibrary) {
    needsPreviewRefresh = false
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

  @ObservationIgnored var onSaveFailureAfterDismissal: (@MainActor (String) -> Void)?

  private func reportSaveFailure(_ message: String) {
    if let onSaveFailureAfterDismissal {
      onSaveFailureAfterDismissal(message)
    } else {
      alertMessage = message
    }
  }

  private(set) var pendingLookCount = 0
  private(set) var isTakingPhoto = false
  private(set) var savedPhotoCount = 0

  @ObservationIgnored weak var photoOutput: VideoPreviewOutput?

  func takePhoto(profile: VideoRecordingProfile) {
    guard !isTakingPhoto else { return }
    guard let frame = photoOutput?.takeLatestFrame() else {
      alertMessage = String(localized: "No camera frame available. Try again.")
      return
    }
    let photo = CameraPhoto(frame: frame, profile: profile, recipe: monitor?.recipe)
    isTakingPhoto = true
    Task {
      defer { isTakingPhoto = false }
      do {
        let data = try await photo.jpeg()
        try await savePhoto(data)
        savedPhotoCount += 1
      } catch {
        alertMessage = String(localized: "Couldn't save the photo. \(error.localizedDescription)")
      }
    }
  }

  func keep(_ video: Video, movieRecipe: FargVideoRenderRecipe?) async {
    pendingRecordingCount += 1
    defer { pendingRecordingCount -= 1 }

    let file = video.file
    let source = VideoSource(cameraRecording: file)
    let colorInfo = Task { await VideoColorInfo.resolve(from: source.asset) }
    saveToPhotoLibrary(file, recipe: movieRecipe, colorInfo: colorInfo)
    async let inferredSourceColorSpace = try? VideoColorSpaceInference.infer(
      from: source.asset
    )
    async let thumbnail = try? source.loadThumbnail(
      size: CGSize(width: 216, height: 156)
    )
    let inspection = await (colorInfo.value, inferredSourceColorSpace, thumbnail)

    let clip = VideoClip(
      source: source,
      displayName: Date.now.formatted(date: .abbreviated, time: .standard),
      colorInfo: inspection.0,
      inferredSourceColorSpace: inspection.1,
      lutInputColorSpace: video.profile.videoInputColorSpace
    )
    recordings.append(CameraRecording(clip: clip, thumbnail: inspection.2))
  }

  /// Keep the recording alive through Photos import and any queued render,
  /// even when the camera has already closed.
  private func saveToPhotoLibrary(
    _ file: CapturedFile,
    recipe: FargVideoRenderRecipe?,
    colorInfo: Task<VideoColorInfo, Never>
  ) {
    if recipe != nil { pendingLookCount += 1 }
    Task {
      defer {
        withExtendedLifetime(file) {}
        if recipe != nil { pendingLookCount -= 1 }
      }
      do {
        try await saveVideo(file.url)
      } catch {
        guard hasReportedPhotoLibraryFailure == false else { return }
        hasReportedPhotoLibraryFailure = true
        reportSaveFailure(
          String(localized: "Couldn't save the original video to Photos. \(error.localizedDescription)")
        )
        return
      }

      guard let recipe else { return }
      let output = URL.temporaryDirectory.appending(path: "Farg-Look-\(UUID()).mov")
      defer { try? FileManager.default.removeItem(at: output) }
      do {
        let info = await colorInfo.value
        try await VideoRenderResourceGate.shared.withPermit {
          try await ParametricVideoExporter().export(
            asset: AVURLAsset(url: file.url),
            recipe: recipe,
            colorInfo: info,
            to: output,
            onProgress: { _ in }
          )
        }
        try await saveVideo(output)
      } catch {
        reportSaveFailure(
          String(localized: "Only the original video was saved. The Look copy failed. \(error.localizedDescription)")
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
