//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

@preconcurrency import AVFoundation
import AVKit
import Camera
import SwiftUI
import UIKit

struct CameraCaptureView: View {

  let library: LUTLibrary

  /// Opens the recorded clips in the editor, in recording order.
  let onEdit: @MainActor @Sendable ([VideoClip], LUT.ID?) -> Void
  let onClose: @MainActor @Sendable () -> Void
  let onSaveFailureAfterDismissal: @MainActor (String) -> Void

  @AppStorage("camera.microphoneEnabled") private var microphoneEnabled = false
  @State private var mode = CameraCaptureMode.video
  @State private var model = CameraCaptureModel()
  @Environment(\.openURL) private var openURL

  private var session: some View {
    let session = VideoCamera(microphoneEnabled: microphoneEnabled, minimumDuration: 0.5) { camera in
      ZStack {
        Color.black.ignoresSafeArea()
        switch camera.status {
        case .available(.running):
          recordingLayout(camera)
        case .available(.interrupted(.inUseByAnotherCamera)):
          ProgressView("Waiting for camera")
        case .available(.starting), .available(.stopped), .available(.interrupted):
          ProgressView().tint(.white)
        case .accessDenied:
          CameraUnavailableMessage(
            title: "Camera access is off",
            message: String(localized: "Allow camera access in Settings to capture videos and photos in Färg."),
            onOpenSettings: openSettings
          )
        case .unavailable(let reason):
          CameraUnavailableMessage(title: "Camera unavailable", message: reason.message, onOpenSettings: nil)
        }
      }
      .onChange(of: camera.status) { _, status in
        if status.isRunning, !camera.microphoneEnabled {
          microphoneEnabled = false
        }
      }
      .overlay(alignment: .topLeading) {
        Button(action: onClose) { Image(systemName: "xmark") }
          .buttonStyle(.glass)
          .buttonBorderShape(.circle)
          .controlSize(.large)
          .disabled(!camera.recordingState.isIdle || model.isTakingPhoto)
          .accessibilityLabel("Close Camera")
          .padding(.horizontal, 16)
      }
      .overlay(alignment: .topTrailing) {
        if camera.status.isRunning {
          Button {
            toggleMicrophone()
          } label: {
            Image(systemName: camera.microphoneEnabled ? "mic.fill" : "mic.slash.fill")
          }
          .buttonStyle(.glass)
          .buttonBorderShape(.circle)
          .controlSize(.large)
          .disabled(!camera.recordingState.isIdle || model.isTakingPhoto)
          .accessibilityLabel(camera.microphoneEnabled ? "Mute microphone" : "Enable microphone")
          .padding(.horizontal, 16)
        }
      }
    }
    .onFailure { model.alertMessage = $0 }
    .onMicrophoneRelease { VideoPlaybackAudioSessionPolicy.configureForMixedPlayback() }

    // The package routes hardware presses to recording only when a movie
    // handler is installed. Keep the same VideoCamera identity in both modes.
    switch mode {
    case .video:
      return session.onVideoCapture { [model, recipe = model.monitor?.movieRecipe] video in
        await model.keep(video, movieRecipe: recipe)
      }
    case .photo:
      return session
    }
  }

  var body: some View {
    session
      .cameraSource(.hardware)
      .preferredColorScheme(.dark)
      .statusBarHidden()
      .onDisappear { model.onSaveFailureAfterDismissal = onSaveFailureAfterDismissal }
      .alert(
        "Something went wrong",
        isPresented: Binding(
          get: { model.alertMessage != nil },
          set: { if $0 == false { model.alertMessage = nil } }
        ),
        presenting: model.alertMessage
      ) { _ in
        Button("OK", role: .cancel) {}
      } message: { message in
        Text(message)
      }
  }

  private func recordingLayout(_ camera: VideoCameraProxy) -> some View {
    ZStack {
      if let monitor = model.monitor {
        CameraMonitorView(camera: camera, monitor: monitor) { error in
          model.stopMonitoring(error: error)
        }
      } else {
        VideoCameraPreview(camera)
      }
    }
    .onChange(of: camera.profile, initial: true) { _, _ in
      model.restorePreview(profile: camera.profile, library: library)
    }
    .onChange(of: library.revision) { _, _ in
      model.refreshPreview(profile: camera.profile, library: library, state: camera.recordingState)
    }
    .onChange(of: camera.recordingState) { _, state in
      if state.isIdle, model.needsPreviewRefresh {
        model.restorePreview(profile: camera.profile, library: library)
      }
    }
    .background {
      if case .photo = mode {
        CameraPhotoReader(camera: camera, model: model)
      }
    }
    .aspectRatio(9 / 16, contentMode: .fit)
    .clipShape(.rect(cornerRadius: 24))
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .overlay(alignment: .top) {
      CameraStatusBar(
        profileName: camera.profile.displayName,
        recordingStartDate: camera.recordingState.recordingStartDate
      )
      .padding(.top, 8)
    }
    .overlay(alignment: .bottom) {
      VStack(spacing: 12) {
        CameraPreviewPicker(
          camera: camera,
          mode: mode,
          library: library,
          selection: model.previewSelection
        ) { selection in
          model.selectPreview(selection, profile: camera.profile, library: library)
        }
        .disabled(!camera.recordingState.isIdle || model.isTakingPhoto)

        Picker("Capture mode", selection: $mode) {
          Text("Video").tag(CameraCaptureMode.video)
          Text("Photo").tag(CameraCaptureMode.photo)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 200)
        .disabled(!camera.recordingState.isIdle || model.isTakingPhoto)

        CameraControlBar(
          hint: captureHint(camera.profile),
          latestThumbnail: model.recordings.last?.thumbnail,
          recordingCount: model.recordings.count,
          canEdit: model.recordings.isEmpty == false
            && model.pendingRecordingCount == 0
            && camera.recordingState.isIdle && !model.isTakingPhoto,
          onEdit: { onEdit(model.recordings.map(\.clip), model.monitor?.look?.id) }
        ) {
          switch mode {
          case .video:
            RecordButton(camera) { state in
              ShutterLabel(appearance: ShutterAppearance(state: state))
            }
          case .photo:
            Button {
              model.takePhoto(profile: camera.profile)
            } label: {
              Circle()
                .fill(.white)
                .padding(7)
                .overlay { Circle().strokeBorder(.white, lineWidth: 4) }
                .frame(width: 80, height: 80)
                .overlay {
                  if model.isTakingPhoto { ProgressView().tint(.black) }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Take Photo")
            .disabled(model.isTakingPhoto)
            .sensoryFeedback(.impact(weight: .medium), trigger: model.savedPhotoCount)
            .onCameraCaptureEvent { event in
              if case .ended = event.phase { model.takePhoto(profile: camera.profile) }
            }
          }
        }
      }
      .padding(.horizontal, 24)
      .padding(.bottom, 16)
    }
  }

  private func captureHint(_ profile: VideoRecordingProfile) -> LocalizedStringResource? {
    switch mode {
    case .video:
      if model.pendingLookCount > 0 { return "Saving Look video…" }
      return model.recordings.isEmpty ? profile.hint : nil
    case .photo:
      if model.isTakingPhoto { return "Saving photo…" }
      switch model.savedPhotoCount {
      case 0: return "Tap to take a photo"
      case 1: return "Photo saved"
      default: return "\(model.savedPhotoCount) photos saved"
      }
    }
  }

  private func toggleMicrophone() {
    if microphoneEnabled {
      microphoneEnabled = false
      return
    }
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .notDetermined, .authorized:
      microphoneEnabled = true
    case .denied, .restricted:
      openSettings()
    @unknown default:
      break
    }
  }

  private func openSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    openURL(url)
  }
}

// MARK: - Content Views

/// The shutter's appearance for the current recording state.
fileprivate struct ShutterAppearance: Hashable {

  let isRecording: Bool
  let isFinishing: Bool

  init(isRecording: Bool, isFinishing: Bool) {
    self.isRecording = isRecording
    self.isFinishing = isFinishing
  }

  init(state: RecordingState) {
    switch state {
    case .idle:
      self.init(isRecording: false, isFinishing: false)
    case .recording:
      self.init(isRecording: true, isFinishing: false)
    case .finishing:
      self.init(isRecording: false, isFinishing: true)
    }
  }
}

/// The recording encoding, and the elapsed time while the shutter is held.
fileprivate struct CameraStatusBar: View {

  let profileName: LocalizedStringResource
  let recordingStartDate: Date?

  var body: some View {
    HStack(spacing: 8) {
      if let recordingStartDate {
        HStack(spacing: 6) {
          Circle()
            .fill(.red)
            .frame(width: 8, height: 8)
          Text(recordingStartDate, style: .timer)
            .monospacedDigit()
        }
        .transition(.opacity)
      } else {
        Text(profileName)
          .transition(.opacity)
      }
    }
    .font(.footnote.weight(.semibold))
    .foregroundStyle(.white)
    .padding(.horizontal, 12)
    .padding(.vertical, 6)
    .glassEffect(.regular, in: .capsule)
    .animation(.snappy, value: recordingStartDate)
  }
}

/// The latest clip, the hold-to-record shutter, and the editor action.
fileprivate struct CameraControlBar<Shutter: View>: View {

  let hint: LocalizedStringResource?
  let latestThumbnail: CGImage?
  let recordingCount: Int
  let canEdit: Bool
  let onEdit: @MainActor @Sendable () -> Void
  @ViewBuilder let shutter: () -> Shutter

  var body: some View {
    VStack(spacing: 16) {
      if let hint {
        Text(hint)
          .font(.footnote.weight(.medium))
          .foregroundStyle(.white)
          .multilineTextAlignment(.center)
          .padding(.horizontal, 12)
          .padding(.vertical, 6)
          .glassEffect(.regular, in: .capsule)
          .transition(.opacity)
      }

      HStack {
        RecordedClipsStack(
          latestThumbnail: latestThumbnail,
          recordingCount: recordingCount
        )

        Spacer()

        shutter()

        Spacer()

        Button(action: onEdit) {
          Image(systemName: "arrow.up")
            .font(.headline)
            .padding(.horizontal, 4)
        }
        .buttonStyle(.borderedProminent)
        .glassEffect(.regular.interactive())
        .controlSize(.large)
        .disabled(canEdit == false)
        .accessibilityLabel("Edit Clips")
        .frame(width: 56)
      }
    }
    .animation(.snappy, value: hint == nil)
  }
}

/// The most recent clip with the number of clips recorded so far.
fileprivate struct RecordedClipsStack: View {

  let latestThumbnail: CGImage?
  let recordingCount: Int

  var body: some View {
    Group {
      if let latestThumbnail {
        Image(decorative: latestThumbnail, scale: 1)
          .resizable()
          .scaledToFill()
      } else {
        Color.white.opacity(0.08)
      }
    }
    .frame(width: 56, height: 56)
    .clipShape(.rect(cornerRadius: 12))
    .overlay(alignment: .topTrailing) {
      if recordingCount > 0 {
        Text(recordingCount, format: .number)
          .font(.caption2.weight(.bold).monospacedDigit())
          .foregroundStyle(.black)
          .padding(.horizontal, 6)
          .frame(minWidth: 20, minHeight: 20)
          .background(.white, in: .capsule)
          .offset(x: 6, y: -6)
          .contentTransition(.numericText(value: Double(recordingCount)))
      }
    }
    .animation(.snappy, value: recordingCount)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      Text(
        "\(recordingCount) clips recorded",
        comment: "Camera clip count. The variable is the number of recorded clips."
      )
    )
  }
}

fileprivate struct ShutterLabel: View {
  let appearance: ShutterAppearance

  var body: some View {
    ZStack {
      Circle()
        .strokeBorder(.white, lineWidth: 4)

      RoundedRectangle(cornerRadius: appearance.isRecording ? 8 : 33)
        .fill(.red)
        .frame(
          width: appearance.isRecording ? 32 : 66,
          height: appearance.isRecording ? 32 : 66
        )
        .opacity(appearance.isFinishing ? 0.4 : 1)
    }
    .frame(width: 80, height: 80)
    .scaleEffect(appearance.isRecording ? 1.15 : 1)
    .animation(.snappy, value: appearance)
    .sensoryFeedback(.impact(weight: .medium), trigger: appearance.isRecording)
  }
}

/// Explains why the camera can't record.
fileprivate struct CameraUnavailableMessage: View {

  let title: LocalizedStringResource
  /// Already localized; system error descriptions arrive this way.
  let message: String
  let onOpenSettings: (@MainActor @Sendable () -> Void)?

  var body: some View {
    ContentUnavailableView {
      Label {
        Text(title)
      } icon: {
        Image(systemName: "video.slash")
      }
    } description: {
      Text(message)
    } actions: {
      if let onOpenSettings {
        Button("Open Settings", action: onOpenSettings)
          .buttonStyle(.glass)
      }
    }
    .foregroundStyle(.white)
  }
}

// MARK: - Formatting Helpers

private extension CameraStatus {
  var isRunning: Bool {
    switch self {
    case .available(.running): true
    case .available(.starting), .available(.stopped), .available(.interrupted), .unavailable, .accessDenied: false
    }
  }
}

private extension CameraStatus.UnavailableReason {
  var message: String {
    switch self {
    case .noCamera: String(localized: "This device has no camera Färg can record with.")
    case .configurationFailed(let message): message
    }
  }
}

extension VideoRecordingProfile {

  fileprivate var displayName: LocalizedStringResource {
    switch self {
    case .appleLog2:
      return "Apple Log 2"
    case .appleLog:
      return "Apple Log"
    case .standard:
      return "Standard"
    }
  }

  fileprivate var hint: LocalizedStringResource {
    switch self {
    case .appleLog2, .appleLog:
      return "Hold to record"
    case .standard:
      return "Hold to record. This iPhone can't record Apple Log."
    }
  }
}

extension RecordingState {

  fileprivate var isIdle: Bool {
    switch self {
    case .idle: true
    case .recording, .finishing: false
    }
  }


  fileprivate var recordingStartDate: Date? {
    switch self {
    case .recording(let startedAt):
      return startedAt
    case .idle, .finishing:
      return nil
    }
  }
}

// MARK: - Previews

#Preview("Control Bar") {
  @Previewable @State var isRecording = false

  ZStack {
    Color.black.ignoresSafeArea()
    VStack {
      CameraStatusBar(
        profileName: "Apple Log 2",
        recordingStartDate: isRecording ? .now : nil
      )
      Spacer()
      CameraControlBar(
        hint: isRecording ? nil : "Hold to record",
        latestThumbnail: nil,
        recordingCount: 2,
        canEdit: !isRecording,
        onEdit: {}
      ) {
        Button { isRecording.toggle() } label: {
          ShutterLabel(appearance: .init(isRecording: isRecording, isFinishing: false))
        }
      }
      .padding(.horizontal, 24)
    }
  }
  .preferredColorScheme(.dark)
}

#Preview("Camera Access Denied") {
  CameraUnavailableMessage(
    title: "Camera access is off",
    message: "Allow camera access in Settings to capture videos and photos in Färg.",
    onOpenSettings: {}
  )
  .background(.black)
  .preferredColorScheme(.dark)
}
