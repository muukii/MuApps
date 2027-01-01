//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

@preconcurrency import AVFoundation
import AVKit
import Camera
import FargMedia
import SwiftUI
import UIKit

/// The complete capture screen. Standalone apps provide only their Look bundle.
public struct CameraCaptureView: View {

  private struct Editor {
    let onRecording: @MainActor (Video, VideoColorInfo) async -> Void
    let onEdit: @MainActor @Sendable (LUT.ID?) -> Void
    let onClose: @MainActor @Sendable () -> Void
    let onSaveFailureAfterDismissal: @MainActor (String) -> Void
  }

  private let library: any CameraLookLibrary
  private let editor: Editor?

  @AppStorage("camera.microphoneEnabled") private var microphoneEnabled = false
  @State private var mode = CameraCaptureMode.video
  @State private var model: CameraCaptureModel
  @State private var hasPhotoAccess: Bool?
  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase

  // Only the editor can keep an original without Photos access. Changing
  // permissions in Settings can terminate the process before a retry.
  private var canCapture: Bool { editor != nil || hasPhotoAccess == true }

  public init(bundledLooksIn bundle: Bundle, defaults: UserDefaults = .standard) {
    library = BundledLookLibrary(bundle: bundle)
    _model = State(initialValue: CameraCaptureModel(defaults: defaults))
    editor = nil
  }

  package init(
    library: any CameraLookLibrary,
    onRecording: @escaping @MainActor (Video, VideoColorInfo) async -> Void,
    onEdit: @escaping @MainActor @Sendable (LUT.ID?) -> Void,
    onClose: @escaping @MainActor @Sendable () -> Void,
    onSaveFailureAfterDismissal: @escaping @MainActor (String) -> Void
  ) {
    self.library = library
    _model = State(initialValue: CameraCaptureModel())
    editor = Editor(
      onRecording: onRecording,
      onEdit: onEdit,
      onClose: onClose,
      onSaveFailureAfterDismissal: onSaveFailureAfterDismissal
    )
  }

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
            message: String(localized: "Allow camera access in Settings to capture videos and photos."),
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
        if let editor {
          Button(action: editor.onClose) { Image(systemName: "xmark") }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .disabled(!camera.recordingState.isIdle || model.isTakingPhoto)
            .accessibilityLabel("Close Camera")
            .padding(.horizontal, 16)
        } else if model.unsavedMovieCount > 0 {
          Button("Retry Save", action: model.retryUnsavedMovies)
            .buttonStyle(.glass)
            .tint(.orange)
            .disabled(!camera.recordingState.isIdle || model.isTakingPhoto)
            .accessibilityValue(Text("^[\(model.unsavedMovieCount) unsaved video](inflect: true)"))
            .padding(.horizontal, 16)
        }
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
    guard canCapture else { return session }
    switch mode {
    case .video:
      let recipe = model.monitor?.movieRecipe
      return session.onVideoCapture { [model, onRecording = editor?.onRecording] video in
        await model.keep(video, movieRecipe: recipe, onRecording: onRecording)
      }
    case .photo:
      return session
    }
  }

  private var cameraSource: CameraSource {
    #if DEBUG && targetEnvironment(simulator)
    if ProcessInfo.processInfo.arguments.contains("-SimulatedCamera") {
      return .simulated(.init())
    }
    #endif
    return .hardware
  }

  public var body: some View {
    session
      .cameraSource(cameraSource)
      .preferredColorScheme(.dark)
      .statusBarHidden()
      .onDisappear { model.onSaveFailureAfterDismissal = editor?.onSaveFailureAfterDismissal }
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
    .task(id: scenePhase) {
      guard editor == nil, scenePhase == .active else { return }
      hasPhotoAccess = await PhotoLibrarySaver.requestAddAccess()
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
          canAddLooks: editor != nil,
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
          latestThumbnail: model.latestThumbnail,
          recordingCount: model.recordingCount,
          canEdit: model.recordingCount > 0
            && model.pendingRecordingCount == 0
            && camera.recordingState.isIdle && !model.isTakingPhoto,
          onEdit: editAction
        ) {
          if canCapture {
            shutter(for: camera)
          } else if hasPhotoAccess == false {
            Button("Open Settings", action: openSettings)
              .buttonStyle(.glass)
              .controlSize(.large)
              .frame(height: 80)
          } else {
            ProgressView().frame(height: 80)
          }
        }
      }
      .padding(.horizontal, 24)
      .padding(.bottom, 16)
    }
  }

  @ViewBuilder
  private func shutter(for camera: VideoCameraProxy) -> some View {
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

  private var editAction: (@MainActor @Sendable () -> Void)? {
    guard let editor else { return nil }
    return { [model] in editor.onEdit(model.monitor?.look?.id) }
  }

  private func captureHint(_ profile: VideoRecordingProfile) -> LocalizedStringResource? {
    if !canCapture {
      return hasPhotoAccess == false ? "Allow saving to Photos to use the shutter." : nil
    }
    switch mode {
    case .video:
      if model.pendingLookCount > 0 { return "Saving Look video…" }
      return model.recordingCount == 0 ? profile.hint : nil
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
  let onEdit: (@MainActor @Sendable () -> Void)?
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

        if let onEdit {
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
        } else {
          // Balance the thumbnail so the shutter stays centered.
          Color.clear.frame(width: 56, height: 1)
        }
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
    case .noCamera: String(localized: "This device has no camera available for recording.")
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
    message: "Allow camera access in Settings to capture videos and photos.",
    onOpenSettings: {}
  )
  .background(.black)
  .preferredColorScheme(.dark)
}
