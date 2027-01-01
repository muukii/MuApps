//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

@preconcurrency import AVFoundation
import Camera
import CoreGraphics
import FargMedia
import Foundation
import Observation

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

/// Keeps only the latest thumbnail and the number of clips for the camera UI.
/// The editor host takes ownership of clips it needs for editing.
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
  func refreshPreview(
    profile: VideoRecordingProfile, library: any CameraLookLibrary, state: RecordingState
  ) {
    switch state {
    case .idle:
      restorePreview(profile: profile, library: library)
    case .recording, .finishing:
      needsPreviewRefresh = true
    }
  }

  /// Resolve the saved ID against the current library and recording profile.
  func restorePreview(profile: VideoRecordingProfile, library: any CameraLookLibrary) {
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
    _ selection: CameraPreviewSelection, profile: VideoRecordingProfile, library: any CameraLookLibrary
  ) {
    guard selection != previewSelection else { return }
    applyPreview(selection, profile: profile, library: library)
    if monitor != nil {
      defaults.set(try? JSONEncoder().encode(selection), forKey: Self.selectionKey)
    }
  }

  private func applyPreview(
    _ selection: CameraPreviewSelection, profile: VideoRecordingProfile, library: any CameraLookLibrary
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

  private(set) var latestThumbnail: CGImage?
  private(set) var recordingCount = 0

  /// The camera returns to idle before the editor has inspected the clip.
  private(set) var pendingRecordingCount = 0

  /// Why the latest recording could not be kept or saved to Photos.
  var alertMessage: String?

  /// The editor can still use each original if Photos access is denied.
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

  /// Capture delivery is serialized by VideoCamera even when a later clip
  /// starts recording before inspection of the previous one finishes.
  func keep(
    _ video: Video,
    movieRecipe: FargVideoRenderRecipe?,
    onRecording: (@MainActor (Video, VideoColorInfo) async -> Void)? = nil
  ) async {
    pendingRecordingCount += 1
    defer {
      // A quick Photos import may finish before the thumbnail reads the file.
      withExtendedLifetime(video.file) {}
      pendingRecordingCount -= 1
    }

    let asset = AVURLAsset(url: video.file.url)
    let movie = PendingMovie(
      file: video.file,
      recipe: movieRecipe,
      colorInfo: Task { await VideoColorInfo.resolve(from: asset) }
    )
    saveToPhotoLibrary(movie, canRetry: onRecording == nil)

    async let thumbnail = try? asset.fargThumbnail(size: CGSize(width: 216, height: 156))
    if let onRecording {
      await onRecording(video, movie.colorInfo.value)
    }
    latestThumbnail = await thumbnail
    recordingCount += 1
  }

  /// A standalone camera has no editor batch to fall back on. Keep failed
  /// originals and the Look selected when they were captured until retried.
  private struct PendingMovie {
    let file: CapturedFile
    let recipe: FargVideoRenderRecipe?
    let colorInfo: Task<VideoColorInfo, Never>
  }

  private var unsavedMovies: [PendingMovie] = []
  var unsavedMovieCount: Int { unsavedMovies.count }

  func retryUnsavedMovies() {
    let movies = unsavedMovies
    unsavedMovies.removeAll()
    for movie in movies {
      saveToPhotoLibrary(movie, canRetry: true)
    }
  }

  /// Keep the recording alive through Photos import and any queued render,
  /// even when the camera has already closed.
  private func saveToPhotoLibrary(_ movie: PendingMovie, canRetry: Bool) {
    if movie.recipe != nil { pendingLookCount += 1 }
    Task {
      defer {
        withExtendedLifetime(movie.file) {}
        if movie.recipe != nil { pendingLookCount -= 1 }
      }
      do {
        try await saveVideo(movie.file.url)
      } catch {
        if canRetry {
          unsavedMovies.append(movie)
          alertMessage = String(
            localized: "Couldn't save the video to Photos. \(error.localizedDescription) Use Retry Save before closing the app."
          )
          return
        }
        guard !hasReportedPhotoLibraryFailure else { return }
        hasReportedPhotoLibraryFailure = true
        reportSaveFailure(
          String(localized: "Couldn't save the original video to Photos. \(error.localizedDescription)")
        )
        return
      }

      guard let recipe = movie.recipe else { return }
      let output = URL.temporaryDirectory.appending(path: "Look-\(UUID()).mov")
      defer { try? FileManager.default.removeItem(at: output) }
      do {
        let info = await movie.colorInfo.value
        let sourceURL = movie.file.url
        try await VideoRenderResourceGate.shared.withPermit {
          try await ParametricVideoExporter().export(
            asset: AVURLAsset(url: sourceURL),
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
  package var videoInputColorSpace: ColorSpaceDescriptor? {
    switch self {
    case .appleLog2: .Apple.appleLog2WideGamut
    case .appleLog: .Apple.appleLogBT2020
    case .standard: nil
    }
  }
}
