import ImageIO
import MuComponents
import SwiftUI

private enum Sample: String, CaseIterable, Identifiable {
  case portrait = "gaku.jpeg"
  case landscape = "orientation_up.HEIC"
  case square = "nasa.jpg"

  var id: Self { self }

  @concurrent func decode() async -> CGImage? {
    guard let url = Bundle.main.url(forResource: rawValue, withExtension: nil),
      let source = CGImageSourceCreateWithURL(url as CFURL, nil)
    else { return nil }
    // Bound decoded memory even for the 12,000-pixel NASA image.
    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: 2560,
    ] as CFDictionary)
  }
}

struct ContentView: View {
  @State private var selection = Sample.portrait

  var body: some View {
    PhotoCarousel(items: Sample.allCases, selection: $selection) { sample in
      SamplePhoto(sample: sample)
    }
    .ignoresSafeArea()
    .background(.black)
    .overlay(alignment: .bottom) {
      HStack(spacing: 8) {
        ForEach(Sample.allCases) { sample in
          Circle()
            .fill(.white.opacity(selection == sample ? 1 : 0.35))
            .frame(width: 7, height: 7)
        }
      }
      .padding(12)
      .background(.black.opacity(0.55), in: Capsule())
      .padding(.bottom, 12)
      .allowsHitTesting(false)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Photo \((Sample.allCases.firstIndex(of: selection) ?? 0) + 1) of \(Sample.allCases.count)")
    }
    .preferredColorScheme(.dark)
    .statusBarHidden()
  }
}

private struct SamplePhoto: View {
  let sample: Sample
  @State private var image: CGImage?
  @State private var failed = false

  var body: some View {
    Group {
      if let image {
        Image(image, scale: 1, label: Text(sample.rawValue))
          .resizable()
          .scaledToFit()
      } else if failed {
        ContentUnavailableView(sample.rawValue, systemImage: "photo.badge.exclamationmark")
      } else {
        ProgressView()
      }
    }
    .task {
      guard image == nil else { return }
      let decoded = await sample.decode()
      if !Task.isCancelled {
        image = decoded
        failed = decoded == nil
      }
    }
  }
}
