import AVKit
import FilCamera
import ImageIO
import MuComponents
import SwiftUI
import UIKit

/// The capture screen.
///
/// This layout is an engineering surface for exercising the capture engine.
/// The production design is chosen from the Mobbin UI research.
struct CameraScreen: View {

  @Namespace private var transition
  @State private var gallery: Gallery?
  @State private var model = CameraModel()
  @State private var focusIndicator: FocusIndicator?
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()

      switch model.status {
      case .preparing:
        ProgressView()
          .tint(.white)
      case .running:
        runningLayout
      case .cameraAccessDenied:
        CameraMessage(
          title: "Camera access is off",
          message: "Allow camera access in Settings to capture ProRAW photos.",
          onOpenSettings: openSettings
        )
      case .cameraUnavailable:
        CameraMessage(
          title: "No camera available",
          message: model.lastErrorMessage ?? "Fil needs an iPhone camera to capture photos.",
          onOpenSettings: nil
        )
      }
    }
    .preferredColorScheme(.dark)
    .statusBarHidden()
    .task {
      await model.start()
    }
    .onChange(of: scenePhase) { _, phase in
      switch phase {
      case .active:
        Task { await model.start() }
      case .inactive, .background:
        break
      @unknown default:
        break
      }
    }
    .fullScreenCover(item: $gallery) { gallery in
      GalleryView(gallery: gallery)
        .navigationTransition(.zoom(sourceID: "recent", in: transition))
    }
    .onCameraCaptureEvent { event in
      guard gallery == nil else { return }
      // Volume buttons and Camera Control capture on release, like the
      // system Camera app.
      switch event.phase {
      case .ended:
        model.capturePhoto()
      case .began, .cancelled:
        break
      @unknown default:
        break
      }
    }
  }

  private var runningLayout: some View {
    VStack(spacing: 0) {
      CaptureOptionsBar(
        formatLabel: model.format?.label ?? "",
        resolutionOptions: resolutionOptions,
        onSelectResolution: { model.select($0) }
      )
      .frame(height: 52)
      .padding(.horizontal, 16)

      CameraPreview(model: model) { location, devicePoint in
        model.focusAndExpose(at: devicePoint)
        withAnimation(.smooth) {
          focusIndicator = FocusIndicator(location: location)
        }
      }
      .aspectRatio(3 / 4, contentMode: .fit)
      .overlay(alignment: .topLeading) {
        focusIndicatorLayer
      }
      .clipped()

      Spacer(minLength: 12)

      if let notice {
        Text(notice)
          .font(.footnote)
          .foregroundStyle(.white.opacity(0.8))
          .multilineTextAlignment(.center)
          .padding(.horizontal, 24)
          .padding(.bottom, 12)
      }

      if case .denied = model.photoLibraryAccess {
        Button("Allow Photos Access", action: openSettings)
          .buttonStyle(.bordered)
          .tint(.yellow)
          .padding(.bottom, 12)
      }

      LensStopPicker(options: lensOptions, onSelect: { model.select($0) })
        .padding(.bottom, 20)

      ShutterBar(
        thumbnail: model.sessionPhotos.first.map { $0.capture.thumbnail ?? Image(systemName: "photo") },
        transition: transition,
        onOpen: {
          if let newest = model.sessionPhotos.first {
            gallery = Gallery(id: newest.id, photos: model.sessionPhotos)
          }
        },
        shutter: ShutterAppearance(state: model.shutterState, canCapture: model.canCapture),
        onShutter: { model.capturePhoto() }
      )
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
  private var notice: String? {
    if case .denied = model.photoLibraryAccess {
      return "Photos access is off, so Fil can't save what you capture."
    }
    if let lastErrorMessage = model.lastErrorMessage {
      return lastErrorMessage
    }
    if case .heif = model.format {
      return "This iPhone doesn't support Apple ProRAW, so Fil captures HEIF."
    }
    return nil
  }

  private var resolutionOptions: [ResolutionOption] {
    model.availableResolutions.map { resolution in
      ResolutionOption(
        resolution: resolution,
        label: resolution.label,
        isSelected: resolution == model.selectedResolution
      )
    }
  }

  private var lensOptions: [LensOption] {
    model.lensStops.map { lensStop in
      LensOption(
        lensStop: lensStop,
        label: lensStop.label,
        isSelected: lensStop == model.activeLensStop
      )
    }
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
  let lensStop: LensStop
  let label: String
  let isSelected: Bool
}

/// The shutter's look. `momentarilyBusy` keeps the ready look on purpose:
/// it only lasts between rapid presses.
fileprivate struct ShutterAppearance: Hashable {
  let isEnabled: Bool
  let isDimmed: Bool
  let isProcessing: Bool

  init(isEnabled: Bool, isDimmed: Bool, isProcessing: Bool) {
    self.isEnabled = isEnabled
    self.isDimmed = isDimmed
    self.isProcessing = isProcessing
  }

  init(state: CameraModel.ShutterState, canCapture: Bool) {
    switch state {
    case .ready, .momentarilyBusy:
      self.init(isEnabled: canCapture, isDimmed: !canCapture, isProcessing: false)
    case .waitingForCapture, .unavailable:
      self.init(isEnabled: false, isDimmed: true, isProcessing: false)
    case .processing:
      self.init(isEnabled: false, isDimmed: true, isProcessing: true)
    }
  }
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
  let onSelect: @MainActor @Sendable (LensStop) -> Void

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

fileprivate struct ShutterBar: View {

  let thumbnail: Image?
  let transition: Namespace.ID
  let onOpen: () -> Void
  let shutter: ShutterAppearance
  let onShutter: @MainActor @Sendable () -> Void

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

      Button(action: onShutter) {
        ZStack {
          Circle()
            .strokeBorder(.white, lineWidth: 4)
            .frame(width: 78, height: 78)
          Circle()
            .fill(.white)
            .frame(width: 64, height: 64)
            .opacity(shutter.isDimmed ? 0.35 : 1)
          if shutter.isProcessing {
            ProgressView()
              .tint(.black)
          }
        }
      }
      .buttonStyle(ShutterButtonStyle())
      .disabled(!shutter.isEnabled)
      .accessibilityLabel("Take photo")

      Spacer()

      Color.clear
        .frame(width: 56, height: 56)
    }
  }
}

/// Owns the shutter's whole appearance, so `disabled` never adds the
/// system's dimming during the brief busy moments between rapid presses.
fileprivate struct ShutterButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.92 : 1)
      .animation(.spring(duration: 0.2), value: configuration.isPressed)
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

// MARK: - Formatting Helpers

extension CaptureFormat {
  fileprivate var label: String {
    switch self {
    case .proRAW:
      return "ProRAW → A11 JPG"
    case .heif:
      return "HEIF"
    }
  }
}

extension PhotoResolution {
  fileprivate var label: String {
    "\(megapixels) MP"
  }
}

extension LensStop {
  fileprivate var label: String {
    Double(displayZoomFactor).formatted(.number.precision(.fractionLength(0...1))) + "×"
  }
}

extension CapturedPhoto {
  fileprivate var thumbnail: Image? {
    previewImage.map {
      Image(decorative: $0, scale: 1, orientation: Image.Orientation(previewOrientation))
    }
  }
}

extension Image.Orientation {
  fileprivate init(_ orientation: CGImagePropertyOrientation) {
    switch orientation {
    case .up:
      self = .up
    case .upMirrored:
      self = .upMirrored
    case .down:
      self = .down
    case .downMirrored:
      self = .downMirrored
    case .left:
      self = .left
    case .leftMirrored:
      self = .leftMirrored
    case .right:
      self = .right
    case .rightMirrored:
      self = .rightMirrored
    @unknown default:
      self = .up
    }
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
          lensStop: LensStop(camera: .ultraWide, cameraZoomFactor: 1, displayZoomFactor: 0.5),
          label: "0.5×",
          isSelected: false
        ),
        LensOption(
          lensStop: LensStop(camera: .wide, cameraZoomFactor: 1, displayZoomFactor: 1),
          label: "1×",
          isSelected: true
        ),
        LensOption(
          lensStop: LensStop(camera: .wide, cameraZoomFactor: 2, displayZoomFactor: 2),
          label: "2×",
          isSelected: false
        ),
        LensOption(
          lensStop: LensStop(camera: .telephoto, cameraZoomFactor: 1, displayZoomFactor: 4),
          label: "4×",
          isSelected: false
        ),
      ],
      onSelect: { _ in }
    )

    ShutterBar(
      thumbnail: nil,
      transition: transition,
      onOpen: {},
      shutter: ShutterAppearance(isEnabled: true, isDimmed: false, isProcessing: false),
      onShutter: {}
    )
    .padding(.horizontal, 32)

    ShutterBar(
      thumbnail: nil,
      transition: transition,
      onOpen: {},
      shutter: ShutterAppearance(isEnabled: false, isDimmed: true, isProcessing: true),
      onShutter: {}
    )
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
      } else if let thumbnail = photo.capture.thumbnail {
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
