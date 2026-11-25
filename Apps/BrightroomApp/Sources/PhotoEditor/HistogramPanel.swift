//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomUI
import SwiftUI

/// The panel over the image column's top leading corner: a histogram of what
/// the canvas shows, over the 8-bit Display P3 values of the pixel under the
/// pointer.
///
/// The chart and the readout are views of their own, so an analysis redraws
/// the chart alone and a pointer move updates the readout alone. VoiceOver
/// reads the panel as one element, the histogram with its clipping; the
/// readout follows the pointer and is left out.
struct HistogramPanel: View {

  private let model: PhotoEditorModel

  @Environment(\.pixelLength) private var pixelLength

  init(model: PhotoEditorModel) {
    self.model = model
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    VStack(spacing: 0) {
      Chart(model: model)

      Readout(model: model)
        .frame(maxHeight: .infinity)
    }
    .frame(width: 220, height: 112)
    .background(.regularMaterial, in: shape)
    .overlay {
      shape.strokeBorder(.separator, lineWidth: pixelLength)
    }
    .accessibilityElement(children: .combine)
  }
}

extension HistogramPanel {

  /// The red, green and blue levels of the latest analysis as filled areas,
  /// added together where they overlap. Empty until the first analysis
  /// arrives.
  struct Chart: View {

    /// Pure primaries rather than the system's red, green and blue, so the
    /// three channels add up to a neutral gray where they overlap.
    private static let channelColors: [Color] = [
      Color(.sRGB, red: 1, green: 0, blue: 0, opacity: 0.6),
      Color(.sRGB, red: 0, green: 1, blue: 0, opacity: 0.6),
      Color(.sRGB, red: 0, green: 0, blue: 1, opacity: 0.6),
    ]

    let model: PhotoEditorModel

    var body: some View {
      let histogram = model.analysis?.histogram
      let levels = histogram?.levels()
      let clipping = histogram.map(Self.clippingDescription(of:))

      Canvas { context, size in
        guard let levels else {
          return
        }

        // Clear of the panel's rounded corners.
        let plot = CGRect(x: 8, y: 8, width: size.width - 16, height: size.height - 8)
        context.blendMode = .plusLighter
        for (channel, color) in zip([levels.red, levels.green, levels.blue], Self.channelColors) {
          context.fill(Self.area(channel, in: plot), with: .color(color))
        }
      }
      .frame(width: 220, height: 88)
      .accessibilityElement()
      .accessibilityLabel(String(localized: "Histogram", bundle: #bundle, comment: "What VoiceOver reads for the histogram over the photo."))
      .accessibilityValue(clipping ?? "")
    }

    /// The share of pixels clipped to black and to white, as VoiceOver reads
    /// the histogram.
    static func clippingDescription(of histogram: OutputAnalysis.Histogram) -> String {
      let shadows = histogram.shadowClipping.formatted(.percent.precision(.fractionLength(1)))
      let highlights = histogram.highlightClipping.formatted(.percent.precision(.fractionLength(1)))
      return String(
        localized: "Shadows clipped \(shadows), highlights clipped \(highlights)",
        bundle: #bundle,
        comment: "What VoiceOver reads for the histogram's value: the first argument is the share of the photo clipped to black, the second the share clipped to white, as percentages."
      )
    }

    /// The area under `levels`, the first at the left edge and the last at
    /// the right edge of `rect`.
    private static func area(_ levels: [Double], in rect: CGRect) -> Path {
      Path { path in
        guard levels.count > 1 else {
          return
        }

        let step = rect.width / CGFloat(levels.count - 1)
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for (index, level) in levels.enumerated() {
          path.addLine(
            to: CGPoint(x: rect.minX + step * CGFloat(index), y: rect.maxY - rect.height * level)
          )
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
      }
    }
  }

  /// The values of the pixel under the pointer, or dashes off the image and
  /// before the first analysis.
  struct Readout: View {

    let model: PhotoEditorModel

    var body: some View {
      Text(Self.text(for: model.pointerColor))
        .font(.subheadline.monospacedDigit())
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }

    /// The red, green and blue values of `color`, or "---" for each without
    /// one.
    static func text(for color: OutputAnalysis.Color?) -> String {
      let red = color.map { Int($0.red).formatted() } ?? "---"
      let green = color.map { Int($0.green).formatted() } ?? "---"
      let blue = color.map { Int($0.blue).formatted() } ?? "---"
      return String(
        localized: "R: \(red)   G: \(green)   B: \(blue)",
        bundle: #bundle,
        comment: "The readout under the histogram: the red, green and blue values (0 to 255) of the pixel under the pointer, or three dashes each off the photo."
      )
    }
  }
}

/// The badge at the top centre of the image column: "Original" while the
/// canvas shows the original, from Show Original or a held M; otherwise,
/// while the gray point is on, the hint to click a neutral area, or for a
/// moment after a rejected click, why it was rejected. VoiceOver announces
/// each message as it shows. It takes no clicks.
struct StatusBadge: View {

  private let model: PhotoEditorModel

  init(model: PhotoEditorModel) {
    self.model = model
  }

  var body: some View {
    if let message {
      Text(message)
        .font(.headline)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: Capsule())
        .padding(.top, 12)
        .allowsHitTesting(false)
        // The badge can stay while its message changes, so each message is
        // announced, not only the first.
        .onChange(of: message, initial: true) { _, message in
          AccessibilityNotification.Announcement(message).post()
        }
    }
  }

  private var message: String? {
    if model.showsOriginal {
      return String(localized: "Original", bundle: #bundle, comment: "The photo without its edits: the badge over the photo while it shows the original, which VoiceOver announces, and the filter strip's first tile, which removes the filter. Also the crop panel's aspect ratio of the photo's own proportions.")
    }
    switch model.grayPointSampling {
    case .off:
      return nil
    case .waiting, .solving:
      return String(localized: "Click a neutral gray area in the photo", bundle: #bundle, comment: "Tells the user to click a neutral area while the gray point waits for a click: the eyedropper's tooltip, the badge over the photo and its VoiceOver announcement.")
    case .rejected:
      return String(localized: "Choose a gray area that is neither black nor white", bundle: #bundle, comment: "The badge over the photo for a moment after a gray point click it cannot use (too dark, clipped or off the photo), and its VoiceOver announcement.")
    }
  }
}
