import AVFoundation
import Camera
import FilCamera
import MuComponents
import SwiftUI
import UIKit

struct CameraScreen: View {

  @Namespace private var transition
  @State private var gallery: Gallery?
  @State private var settings = CameraSettings(position: .back, photoResolution: .full)
  @State private var sessionPhotos: [SessionPhoto] = []
  @State private var canSave: Bool?
  @State private var lastErrorMessage: String?
  @State private var focusIndicator: FocusIndicator?
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL

  // Avoid a permission prompt when no back camera exists, including Simulator.
  private static let source: CameraSource? = {
    #if DEBUG && targetEnvironment(simulator)
    if ProcessInfo.processInfo.arguments.contains("-FilSimulatedCamera") {
      return .simulated(.init())
    }
    #endif
    guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
    else { return nil }
    return .hardware
  }()

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()

      if let source = Self.source {
        Camera(settings: $settings, photo: .appleProRAW(fallback: .heif), lenses: .physical()) { camera in
          switch camera.status {
          case .available(.running):
            runningLayout(camera)
              .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                canSave = await PhotoLibrary.requestAddAccess()
              }
          case .available:
            ProgressView().tint(.white)
          case .accessDenied:
            CameraMessage(
              title: "Camera access is off",
              message: "Allow camera access in Settings to capture ProRAW photos.",
              onOpenSettings: openSettings
            )
          case .unavailable(.noCamera):
            noCamera
          case .unavailable(.configurationFailed(let message)):
            CameraMessage(title: "No camera available", message: message, onOpenSettings: nil)
          }
        }
        .onPhotoCapture(isEnabled: canSave == true && gallery == nil) { photo in
          do {
            if let saved = try await PhotoLibrary.save(photo) {
              sessionPhotos.insert(saved, at: 0)
              if sessionPhotos.count > 20 { sessionPhotos.removeLast() }
            }
            lastErrorMessage = nil
          } catch {
            lastErrorMessage = error.localizedDescription
          }
        }
        .onFailure { lastErrorMessage = $0.message }
        .cameraSource(source)
      } else {
        noCamera
      }
    }
    .preferredColorScheme(.dark)
    .statusBarHidden()
    .fullScreenCover(item: $gallery) { gallery in
      GalleryView(gallery: gallery)
        .navigationTransition(.zoom(sourceID: "recent", in: transition))
    }
  }

  private var noCamera: some View {
    CameraMessage(
      title: "No camera available",
      message: "Fil needs an iPhone camera to capture photos.",
      onOpenSettings: nil
    )
  }

  private func runningLayout(_ camera: CameraProxy) -> some View {
    let standard = camera.photoResolution(for: .standard)
    let full = camera.photoResolution(for: .full)
    let selected = camera.photoResolution(for: settings.photoResolution)
    let sizes = standard == full ? [standard] : [standard, full]
    return VStack(spacing: 0) {
      CaptureOptionsBar(
        formatLabel: camera.photoFormat == .appleProRAW ? "ProRAW → A11 JPG" : camera.photoFormat?.label ?? "",
        resolutionOptions: sizes.compactMap { size in
          guard let size else { return nil }
          return ResolutionOption(
            resolution: size,
            label: "\(size.width * size.height / 1_000_000) MP",
            isSelected: size == selected
          )
        },
        onSelectResolution: { size in
          guard standard != full else { return }
          settings.photoResolution = size == standard ? .standard : .full
        }
      )
      .frame(height: 52)
      .padding(.horizontal, 16)

      CameraPreview(camera, contentMode: .fit) { preview in
        Color.clear
          .contentShape(.rect)
          .gesture(SpatialTapGesture().onEnded { tap in
            guard let point = preview.devicePoint(from: tap.location) else { return }
            settings.focus(at: point)
            withAnimation(.smooth) {
              focusIndicator = FocusIndicator(location: tap.location)
            }
          })
      }
      .aspectRatio(3 / 4, contentMode: .fit)
      .overlay(alignment: .topLeading) {
        focusIndicatorLayer
      }
      .clipped()

      Spacer(minLength: 12)

      if let notice = notice(for: camera.photoFormat) {
        Text(notice)
          .font(.footnote)
          .foregroundStyle(.white.opacity(0.8))
          .multilineTextAlignment(.center)
          .padding(.horizontal, 24)
          .padding(.bottom, 12)
      }

      if canSave == false {
        Button("Allow Photos Access", action: openSettings)
          .buttonStyle(.bordered)
          .tint(.yellow)
          .padding(.bottom, 12)
      }

      LensStopPicker(
        options: camera.lenses.map { lens in
          LensOption(lensStop: lens, label: lens.label, isSelected: lens == settings.lens)
        },
        onSelect: { settings.lens = $0 }
      )
      .padding(.bottom, 20)

      ShutterBar(
        thumbnail: sessionPhotos.first.map { $0.thumbnailImage ?? Image(systemName: "photo") },
        transition: transition,
        onOpen: {
          if let newest = sessionPhotos.first {
            gallery = Gallery(id: newest.id, photos: sessionPhotos)
          }
        }
      ) {
        Shutter(camera) { state in
          ShutterFace(state: state)
        }
      }
      .padding(.horizontal, 32)
      .padding(.bottom, 16)
    }
  }

  @ViewBuilder
  private var focusIndicatorLayer: some View {
    if let focusIndicator {
      FocusSquare()
        .id(focusIndicator.id)
        .position(focusIndicator.location)
        .transition(.opacity)
        .task(id: focusIndicator.id) {
          try? await Task.sleep(for: .seconds(1.2))
          guard self.focusIndicator?.id == focusIndicator.id else { return }
          withAnimation(.smooth) {
            self.focusIndicator = nil
          }
        }
    }
  }

  /// Explains why the shutter can't save photos, or the last capture failure.
  private func notice(for format: PhotoFormat?) -> String? {
    if canSave == false {
      return "Photos access is off, so Fil can't save what you capture."
    }
    if let lastErrorMessage {
      return lastErrorMessage
    }
    if case .heif = format {
      return "This iPhone doesn't support Apple ProRAW, so Fil captures HEIF."
    }
    return nil
  }

  private func openSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    openURL(url)
  }
}

// MARK: - Content Views

fileprivate struct FocusIndicator: Identifiable {
  let id = UUID()
  let location: CGPoint
}

fileprivate struct ResolutionOption: Hashable {
  let resolution: PhotoResolution
  let label: String
  let isSelected: Bool
}

fileprivate struct LensOption: Hashable {
  let lensStop: CameraLens
  let label: String
  let isSelected: Bool
}

fileprivate struct CaptureOptionsBar: View {

  let formatLabel: String
  let resolutionOptions: [ResolutionOption]
  let onSelectResolution: @MainActor @Sendable (PhotoResolution) -> Void

  var body: some View {
    HStack(spacing: 12) {
      Text(formatLabel)
        .font(.system(size: 13, weight: .bold, design: .rounded))
        .foregroundStyle(.black)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.yellow, in: .rect(cornerRadius: 4))

      Spacer()

      ForEach(resolutionOptions, id: \.resolution) { option in
        Button {
          onSelectResolution(option.resolution)
        } label: {
          Text(option.label)
            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(option.isSelected ? .yellow : .white.opacity(0.7))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(option.isSelected ? .isSelected : [])
      }
    }
  }
}

fileprivate struct LensStopPicker: View {

  let options: [LensOption]
  let onSelect: @MainActor @Sendable (CameraLens) -> Void

  var body: some View {
    HStack(spacing: 10) {
      ForEach(options, id: \.lensStop) { option in
        Button {
          onSelect(option.lensStop)
        } label: {
          Text(option.label)
            .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
            .foregroundStyle(option.isSelected ? .yellow : .white)
            .frame(width: 44, height: 44)
            .background(.white.opacity(option.isSelected ? 0.22 : 0.1), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(option.isSelected ? .isSelected : [])
      }
    }
  }
}

fileprivate struct ShutterBar<Control: View>: View {

  let thumbnail: Image?
  let transition: Namespace.ID
  let onOpen: () -> Void
  @ViewBuilder let control: () -> Control

  var body: some View {
    HStack {
      Button(action: onOpen) {
        if let thumbnail {
          thumbnail
            .resizable()
            .scaledToFill()
        } else {
          Color.white.opacity(0.08)
        }
      }
      .buttonStyle(.plain)
      .disabled(thumbnail == nil)
      .frame(width: 56, height: 56)
      .clipShape(.rect(cornerRadius: 8))
      .matchedTransitionSource(id: "recent", in: transition)
      .accessibilityLabel("View recent photos")

      Spacer()

      control()

      Spacer()

      Color.clear
        .frame(width: 56, height: 56)
    }
  }
}

fileprivate struct ShutterFace: View {
  let state: ShutterState

  var body: some View {
    ZStack {
      Circle()
        .strokeBorder(.white, lineWidth: 4)
        .frame(width: 78, height: 78)
      Circle()
        .fill(.white)
        .frame(width: 64, height: 64)
        .opacity(state.isDimmed ? 0.35 : 1)
      if state.showsProgress {
        ProgressView().tint(.black)
      }
    }
    .scaleEffect(state.isPressed ? 0.92 : 1)
    .animation(.spring(duration: 0.2), value: state.isPressed)
  }
}

fileprivate struct FocusSquare: View {

  @State private var isSettled = false

  var body: some View {
    Rectangle()
      .strokeBorder(.yellow, lineWidth: 1.5)
      .frame(width: 72, height: 72)
      .scaleEffect(isSettled ? 1 : 1.35)
      .onAppear {
        withAnimation(.spring(duration: 0.3)) {
          isSettled = true
        }
      }
      .allowsHitTesting(false)
  }
}

fileprivate struct CameraMessage: View {

  let title: String
  let message: String
  let onOpenSettings: (@MainActor @Sendable () -> Void)?

  var body: some View {
    VStack(spacing: 12) {
      Text(title)
        .font(.headline)
      Text(message)
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.7))
        .multilineTextAlignment(.center)
      if let onOpenSettings {
        Button("Open Settings", action: onOpenSettings)
          .buttonStyle(.borderedProminent)
          .tint(.yellow)
          .foregroundStyle(.black)
          .padding(.top, 8)
      }
    }
    .foregroundStyle(.white)
    .padding(32)
  }
}

extension SessionPhoto {
  fileprivate var thumbnailImage: Image? {
    thumbnail.map { Image(decorative: $0, scale: 1) }
  }
}

// MARK: - Previews

#Preview("Controls") {
  @Previewable @Namespace var transition
  VStack(spacing: 24) {
    CaptureOptionsBar(
      formatLabel: "ProRAW",
      resolutionOptions: [
        ResolutionOption(
          resolution: PhotoResolution(width: 4032, height: 3024),
          label: "12 MP",
          isSelected: false
        ),
        ResolutionOption(
          resolution: PhotoResolution(width: 8064, height: 6048),
          label: "48 MP",
          isSelected: true
        ),
      ],
      onSelectResolution: { _ in }
    )
    .padding(.horizontal, 16)

    LensStopPicker(
      options: [
        LensOption(
          lensStop: CameraLens(id: "0.5", position: .back, kind: .ultraWide, crop: 1, displayZoom: 0.5),
          label: "0.5×",
          isSelected: false
        ),
        LensOption(
          lensStop: CameraLens(id: "1", position: .back, kind: .wide, crop: 1, displayZoom: 1),
          label: "1×",
          isSelected: true
        ),
        LensOption(
          lensStop: CameraLens(id: "2", position: .back, kind: .wide, crop: 2, displayZoom: 2),
          label: "2×",
          isSelected: false
        ),
        LensOption(
          lensStop: CameraLens(id: "4", position: .back, kind: .telephoto, crop: 1, displayZoom: 4),
          label: "4×",
          isSelected: false
        ),
      ],
      onSelect: { _ in }
    )

    ShutterBar(
      thumbnail: nil,
      transition: transition,
      onOpen: {}
    ) {
      ShutterFace(state: .init(phase: .ready))
    }
    .padding(.horizontal, 32)

    ShutterBar(
      thumbnail: nil,
      transition: transition,
      onOpen: {}
    ) {
      ShutterFace(state: .init(phase: .busy(.processing)))
    }
    .padding(.horizontal, 32)
  }
  .frame(maxWidth: .infinity, maxHeight: .infinity)
  .background(.black)
}

#Preview("Camera access denied") {
  CameraMessage(
    title: "Camera access is off",
    message: "Allow camera access in Settings to capture ProRAW photos.",
    onOpenSettings: {}
  )
  .frame(maxWidth: .infinity, maxHeight: .infinity)
  .background(.black)
}

private struct Gallery: Identifiable {
  let id: URL
  let photos: [SessionPhoto]
}

private struct GalleryView: View {
  let gallery: Gallery
  @State private var selection: URL
  @Environment(\.dismiss) private var dismiss

  init(gallery: Gallery) {
    self.gallery = gallery
    _selection = State(initialValue: gallery.id)
  }

  var body: some View {
    PhotoCarousel(items: gallery.photos, selection: $selection) { photo in
      GalleryPhoto(photo: photo, selected: selection == photo.id)
    }
    .background(Color.black.ignoresSafeArea())
    .overlay(alignment: .topTrailing) {
      Button("Close", systemImage: "xmark") { dismiss() }
        .labelStyle(.iconOnly)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .padding()
    }
    .overlay(alignment: .bottom) {
      if let index = gallery.photos.firstIndex(where: { $0.id == selection }) {
        Text("\(index + 1) / \(gallery.photos.count)")
          .font(.subheadline.monospacedDigit())
          .padding(.horizontal, 14)
          .padding(.vertical, 8)
          .background(.black.opacity(0.55), in: Capsule())
          .padding()
          .allowsHitTesting(false)
      }
    }
    .preferredColorScheme(.dark)
    .statusBarHidden()
  }
}

private struct GalleryPhoto: View {
  let photo: SessionPhoto
  let selected: Bool
  @State private var image: CGImage?

  var body: some View {
    Group {
      if let image {
        Image(decorative: image, scale: 1)
          .resizable()
          .scaledToFit()
      } else if let thumbnail = photo.thumbnailImage {
        thumbnail.resizable().scaledToFit()
      } else {
        ProgressView()
      }
    }
    .task(id: selected) {
      guard selected else {
        image = nil
        return
      }
      let decoded = try? await photo.image(maxPixelSize: 4096)
      if !Task.isCancelled { image = decoded }
    }
  }
}
