import SwiftUI
import Viewfinder

/// What the labs keep of a delivered `Photo`. The `Photo` itself is not kept, so its file in the
/// library's cache directory is deleted as soon as the delivery closure returns.
struct CapturedShot: Identifiable {
  let id = UUID()
  let preview: Image?
  let format: PhotoFormat
  let pixelSize: CGSize

  init(_ photo: Photo) {
    preview = photo.preview.map { Image(decorative: $0, scale: 1) }
    format = photo.format
    pixelSize = photo.pixelSize
  }

  var caption: String {
    "\(format.displayName)\n\(Int(pixelSize.width))×\(Int(pixelSize.height))"
  }
}

extension PhotoFormat {
  var displayName: String {
    switch self {
    case .appleProRAW: "ProRAW"
    case .heif: "HEIF"
    case .jpeg: "JPEG"
    }
  }
}

/// Newest first. Shows the format and pixel size the device actually delivered.
struct ShotStrip: View {
  let shots: [CapturedShot]

  var body: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 8) {
        ForEach(shots) { shot in
          VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 6)
              .fill(.gray.opacity(0.3))
              .overlay { shot.preview?.resizable().scaledToFill() }
              .frame(width: 64, height: 64)
              .clipShape(.rect(cornerRadius: 6))
            Text(shot.caption)
              .font(.caption2.monospacedDigit())
              .multilineTextAlignment(.center)
          }
        }
      }
      .padding(.horizontal)
    }
    .scrollBounceBehavior(.basedOnSize)
    .frame(height: 96)
  }
}

extension View {
  /// Shows the camera's `failure` in an alert and clears it on dismissal.
  func alertsFailures(of camera: Camera) -> some View {
    alert(
      "Camera Failure",
      isPresented: Binding(
        get: { camera.failure != nil },
        set: { if $0 == false { camera.failure = nil } }
      ),
      presenting: camera.failure
    ) { _ in
      Button("OK") {}
    } message: { failure in
      Text(failure.message)
    }
  }
}

#Preview("Shot strip") {
  ShotStrip(shots: [])
}
