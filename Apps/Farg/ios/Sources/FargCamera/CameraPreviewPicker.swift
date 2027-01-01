//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Camera
import FargMedia
import SwiftUI

struct CameraPreviewPicker: View {
  let camera: VideoCameraProxy
  let mode: CameraCaptureMode
  let library: any CameraLookLibrary
  let canAddLooks: Bool
  let selection: CameraPreviewSelection
  let onSelect: (CameraPreviewSelection) -> Void

  @State private var isExpanded = false

  var body: some View {
    VStack(spacing: 0) {
      Button {
        withAnimation(.snappy) { isExpanded.toggle() }
      } label: {
        HStack(spacing: 8) {
          Label("LUT Preview", systemImage: "camera.filters")
            .font(.caption.weight(.medium))
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .layoutPriority(1)
          if selectedLook?.editorDiagnostic == .unmanaged {
            LUTUnmanagedContractBadge()
          }
          Text(verbatim: selection.title(look: selectedLook))
            .font(.footnote.weight(.semibold))
            .lineLimit(isExpanded ? 2 : 1)
            .truncationMode(.middle)
          Image(systemName: "chevron.up")
            .font(.caption.bold())
            .rotationEffect(.degrees(isExpanded ? 180 : 0))
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
      .accessibilityHint(Text(saveHint))

      if isExpanded {
        CameraPreviewStrip(
          library: library,
          canAddLooks: canAddLooks,
          selection: selection,
          onSelect: onSelect,
          camera: camera
        )
        .id(camera.profile)
        .transition(.opacity)
        Text(saveHint)
          .font(.caption2)
          .foregroundStyle(.white.opacity(0.8))
          .multilineTextAlignment(.center)
          .padding(.horizontal, 12)
          .padding(.vertical, 10)
          .transition(.opacity)
      }
    }
    .foregroundStyle(.white)
    .background(.black.opacity(0.52), in: .rect(cornerRadius: 22))
    .glassEffect(.regular, in: .rect(cornerRadius: 22))
  }

  private var saveHint: LocalizedStringResource {
    switch mode {
    case .video:
      if case .look = selection { return "Saves the original and a video with this Look." }
      return "Saves only the original video."
    case .photo:
      return "Saves one video frame with the selected preview."
    }
  }

  private var selectedLook: LUT? {
    guard case .look(let id) = selection else { return nil }
    return library.lut(id: id)
  }
}

fileprivate struct CameraPreviewStrip: View {
  let library: any CameraLookLibrary
  let canAddLooks: Bool
  let selection: CameraPreviewSelection
  let onSelect: (CameraPreviewSelection) -> Void
  let camera: VideoCameraProxy

  @State private var source: LUTPreviewSourceImage?
  @State private var previewModels = LUTPreviewModelStore()

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView(.horizontal) {
        LazyHStack(alignment: .top, spacing: 10) {
          choice(.original)
          choice(.rec709)
          Rectangle().fill(.white.opacity(0.35)).frame(width: 1, height: 60)
          let looks = library.luts(in: .look)
          if looks.isEmpty {
            Text(canAddLooks ? "Add Look LUTs in Settings" : "No Looks available")
              .font(.caption)
              .foregroundStyle(.white.opacity(0.85))
              .frame(width: 110)
              .frame(minHeight: 60)
          }
          ForEach(looks) { look in
            choice(.look(look.id), look: look)
          }
        }
        .padding(.horizontal, 12)
      }
      .scrollIndicators(.hidden)
      .fixedSize(horizontal: false, vertical: true)
      .onAppear { proxy.scrollTo(selection, anchor: .center) }
      .onChange(of: selection) { _, choice in
        withAnimation(.snappy) { proxy.scrollTo(choice, anchor: .center) }
      }
    }
    .environment(previewModels)
    .background {
      CameraPreviewStill(camera: camera) { source = $0 }
    }
  }

  private func choice(_ option: CameraPreviewSelection, look: LUT? = nil) -> some View {
    let isSelected = option == selection
    let title = option.title(look: look)
    let isUnavailable = look.map { $0.editorRenderMode == nil } ?? false
    return Button {
      onSelect(option)
    } label: {
      VStack(spacing: 5) {
        thumbnail(option, look: look, isUnavailable: isUnavailable)
          .frame(width: 78, height: 60)
          .clipShape(.rect(cornerRadius: 10))
          .overlay {
            if isSelected {
              RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: 2)
            }
          }
          .overlay(alignment: .topTrailing) {
            if isSelected {
              Image(systemName: "checkmark.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.black, .white)
                .padding(4)
            }
          }
          .overlay(alignment: .bottom) {
            if look?.editorDiagnostic == .unmanaged {
              Text("Unmanaged")
                .font(.caption2.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(.orange)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(.black.opacity(0.8), in: .capsule)
                .padding(4)
            }
          }
        Text(verbatim: title)
          .font(.caption.weight(isSelected ? .bold : .regular))
          .lineLimit(1)
          .truncationMode(.middle)
      }
      .frame(width: 78)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .disabled(isUnavailable)
    .accessibilityLabel(title)
    .accessibilityValue(look?.previewStatus ?? "")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .id(option)
  }

  @ViewBuilder
  private func thumbnail(
    _ option: CameraPreviewSelection, look: LUT?, isUnavailable: Bool
  ) -> some View {
    if isUnavailable {
      Text(look?.previewStatus ?? "")
        .font(.caption2.weight(.medium))
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.12))
    } else if let source {
      switch option {
      case .original:
        Image(decorative: source.image, scale: 1)
          .resizable()
          .scaledToFill()
      case .rec709, .look:
        LUTPreviewImageView(
          source: source,
          lut: look,
          library: library,
          colorGradePlan: try? CameraMonitor.plan(for: look),
          colorGradeRole: .look
        )
      }
    } else {
      Color.white.opacity(0.12).overlay { Image(systemName: "camera.filters") }
    }
  }
}

private extension CameraPreviewSelection {
  func title(look: LUT?) -> String {
    switch self {
    case .original: String(localized: "Original")
    case .rec709: "Rec.709"
    case .look: look?.name ?? String(localized: "Look LUT")
    }
  }
}

private extension LUT {
  var previewStatus: String? {
    switch colorSpaceContractStatus {
    case .needsReview: String(localized: "Needs Review")
    case .unsupportedInput: String(localized: "Unsupported Input")
    case .unsupportedOutput: String(localized: "Unsupported Output")
    case .ready, .unmanaged: editorDiagnostic == .unmanaged ? String(localized: "Unmanaged") : nil
    }
  }
}

#Preview("Camera LUT picker") {
  @Previewable @State var selection: CameraPreviewSelection = .original
  @Previewable @State var library = BundledLookLibrary(bundle: .main)
  VideoCamera { camera in
    VideoCameraPreview(camera)
      .overlay(alignment: .bottom) {
        CameraPreviewPicker(
          camera: camera, mode: .video, library: library, canAddLooks: false, selection: selection
        ) {
          selection = $0
        }
        .padding()
      }
  }
  .cameraSource(.simulated(.init()))
  .preferredColorScheme(.dark)
}
