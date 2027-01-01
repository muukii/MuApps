//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import FargMedia
import SwiftUI

/// Adjusts one Farg color axis by dragging relative to its current value.
///
/// Callers supply the authored range, neutral value, quantization step, and
/// semantic gradient, allowing Color Mixer, Temperature, and Tint controls to
/// share one interaction without coupling this view to their model types. The
/// full surface uses a direction-aware UIKit pan recognizer: orthogonal scroll
/// gestures remain available, while a same-axis slider owns touches that begin
/// on its track.
struct ColorAdjustmentSlider: View {

  /// The authored and visual axis of the slider.
  enum Orientation: Equatable, Sendable {
    /// Lower values appear at the leading edge and higher values at the trailing edge.
    case horizontal

    /// Lower values appear at the bottom and higher values at the top.
    case vertical
  }

  @Binding private var value: Double
  private let range: ClosedRange<Double>
  private let step: Double
  private let neutralValue: Double
  private let gradient: Gradient
  private let orientation: Orientation
  private let onEditingChanged: @MainActor @Sendable (Bool) -> Void

  @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.layoutDirection) private var layoutDirection
  @State private var trackingOrigin: Double?
  @State private var edgeStretch: CGFloat = 0
  @State private var haptics = FargGestureHaptics()

  /// Creates a color-adjustment slider with caller-owned value semantics.
  ///
  /// A positive `step` quantizes authored values; zero or a negative value
  /// keeps them continuous. The neutral value must fall inside `range` so the
  /// track can always render its reference marker. Horizontal is the default;
  /// vertical callers provide their desired primary-axis length through layout.
  init(
    value: Binding<Double>,
    range: ClosedRange<Double>,
    step: Double,
    neutralValue: Double,
    gradient: Gradient,
    orientation: Orientation = .horizontal,
    onEditingChanged: @escaping @MainActor @Sendable (Bool) -> Void = { _ in }
  ) {
    precondition(range.lowerBound < range.upperBound, "Color adjustment range must have a span.")
    precondition(range.contains(neutralValue), "Neutral value must be inside the slider range.")

    self._value = value
    self.range = range
    self.step = step
    self.neutralValue = neutralValue
    self.gradient = gradient
    self.orientation = orientation
    self.onEditingChanged = onEditingChanged
  }

  var body: some View {
    GeometryReader { proxy in
      ColorAdjustmentSliderOrientedTrack(
        orientation: orientation,
        gradient: gradient,
        valueProgress: visualProgress(for: value),
        neutralProgress: visualProgress(for: neutralValue),
        edgeStretch: visualEdgeStretch
      )
      .contentShape(Rectangle())
      .gesture(
        ColorAdjustmentSliderPanGesture(
          orientation: orientation,
          isEnabled: isEnabled
        ) { event in
          handlePan(event, length: primaryLength(of: proxy.size))
        }
      )
    }
    .frame(width: defaultWidth, height: defaultHeight)
    .frame(minWidth: 44, minHeight: 44)
    .opacity(isEnabled ? 1 : 0.45)
    .accessibilityElement(children: .ignore)
    .accessibilityAdjustableAction(adjustAccessibilityValue)
    .onDisappear {
      haptics.cancel()
    }
  }

  private var span: Double {
    range.upperBound - range.lowerBound
  }

  private var defaultWidth: CGFloat? {
    switch orientation {
    case .horizontal:
      nil
    case .vertical:
      44
    }
  }

  private var defaultHeight: CGFloat? {
    switch orientation {
    case .horizontal:
      44
    case .vertical:
      nil
    }
  }

  private var visualEdgeStretch: CGFloat {
    switch orientation {
    case .horizontal:
      switch layoutDirection {
      case .leftToRight:
        edgeStretch
      case .rightToLeft:
        -edgeStretch
      @unknown default:
        edgeStretch
      }
    case .vertical:
      edgeStretch
    }
  }

  private func visualProgress(for value: Double) -> CGFloat {
    let logicalProgress = CGFloat(
      (clamp(value) - range.lowerBound) / span
    )
    switch orientation {
    case .horizontal:
      switch layoutDirection {
      case .leftToRight:
        return logicalProgress
      case .rightToLeft:
        return 1 - logicalProgress
      @unknown default:
        return logicalProgress
      }
    case .vertical:
      return logicalProgress
    }
  }

  private func primaryLength(of size: CGSize) -> CGFloat {
    switch orientation {
    case .horizontal:
      size.width
    case .vertical:
      size.height
    }
  }

  private func handlePan(
    _ event: ColorAdjustmentSliderPanGesture.Event,
    length: CGFloat
  ) {
    switch event {
    case .began:
      trackingOrigin = value
      haptics.touchDown()
      haptics.begin()
      onEditingChanged(true)

    case .changed(let translation, let velocity):
      guard let trackingOrigin else { return }
      haptics.update(speed: abs(velocity))
      updateValue(
        from: trackingOrigin,
        translation: translation,
        length: length
      )

    case .ended(let translation, let velocity):
      guard let trackingOrigin else { return }
      finishTracking(
        from: trackingOrigin,
        translation: translation,
        velocity: velocity,
        length: length
      )
      haptics.end()
      self.trackingOrigin = nil
      onEditingChanged(false)

    case .cancelled:
      haptics.cancel()
      guard trackingOrigin != nil else { return }
      cancelTracking()
      trackingOrigin = nil
      onEditingChanged(false)
    }
  }

  private func cancelTracking() {
    guard accessibilityReduceMotion == false else {
      edgeStretch = 0
      return
    }

    withAnimation(.spring(response: 0.22, dampingFraction: 0.9)) {
      edgeStretch = 0
    }
  }

  private func updateValue(from origin: Double, translation: CGFloat, length: CGFloat) {
    let proposedValue = proposedValue(
      from: origin,
      translation: translation,
      length: length
    )
    value = quantize(proposedValue)
    edgeStretch = rubberBandedEdgeStretch(for: proposedValue, length: length)
  }

  private func finishTracking(
    from origin: Double,
    translation: CGFloat,
    velocity: CGFloat,
    length: CGFloat
  ) {
    let finalTranslation: CGFloat
    if accessibilityReduceMotion {
      finalTranslation = translation
    } else {
      // UIKit reports points per second. Project only a few milliseconds so
      // release retains a subtle UISlider-like glide rather than coasting.
      let maximumGlide = length * 0.035
      let glide = min(max(velocity * 0.012, -maximumGlide), maximumGlide)
      finalTranslation = translation + glide
    }

    let targetValue = quantize(
      proposedValue(
        from: origin,
        translation: finalTranslation,
        length: length
      )
    )

    guard accessibilityReduceMotion == false else {
      value = targetValue
      edgeStretch = 0
      return
    }

    withAnimation(.spring(response: 0.22, dampingFraction: 0.9)) {
      value = targetValue
      edgeStretch = 0
    }
  }

  private func proposedValue(
    from origin: Double,
    translation: CGFloat,
    length: CGFloat
  ) -> Double {
    let direction: Double
    switch orientation {
    case .horizontal:
      switch layoutDirection {
      case .leftToRight:
        direction = 1
      case .rightToLeft:
        direction = -1
      @unknown default:
        direction = 1
      }
    case .vertical:
      // UIKit's Y translation grows downward; authored values grow upward.
      direction = -1
    }

    let translatedFraction = Double(translation / max(length, 1)) * direction
    return origin + translatedFraction * span
  }

  private func rubberBandedEdgeStretch(
    for proposedValue: Double,
    length: CGFloat
  ) -> CGFloat {
    let overflowValue = proposedValue - clamp(proposedValue)
    guard overflowValue != 0 else { return 0 }

    let overflowPoints = CGFloat(overflowValue / span) * length
    let rubberBandDimension: CGFloat = 28
    let coefficient: CGFloat = 0.42
    let magnitude =
      (1 - 1 / (abs(overflowPoints) * coefficient / rubberBandDimension + 1))
      * rubberBandDimension
    return min(magnitude, 10) * (overflowPoints < 0 ? -1 : 1)
  }

  private func adjustAccessibilityValue(_ direction: AccessibilityAdjustmentDirection) {
    let increment = step > 0 ? step : span / 100
    switch direction {
    case .increment:
      value = quantize(value + increment)
    case .decrement:
      value = quantize(value - increment)
    @unknown default:
      break
    }
  }

  private func quantize(_ proposedValue: Double) -> Double {
    let clampedValue = clamp(proposedValue)
    guard step > 0 else { return clampedValue }
    let offset = ((clampedValue - range.lowerBound) / step).rounded() * step
    return clamp(range.lowerBound + offset)
  }

  private func clamp(_ proposedValue: Double) -> Double {
    min(max(proposedValue, range.lowerBound), range.upperBound)
  }

}

/// Canonical semantic tracks for Farg's production color adjustments.
enum ColorAdjustmentSliderGradients {

  /// Cool blue through neutral gray to warm amber.
  static let temperature = Gradient(colors: [
    Color(red: 0.18, green: 0.48, blue: 0.98),
    Color(white: 0.72),
    Color(red: 1, green: 0.50, blue: 0.12),
  ])

  /// Green through neutral gray to magenta.
  static let tint = Gradient(colors: [
    Color(red: 0.20, green: 0.72, blue: 0.34),
    Color(white: 0.62),
    Color(red: 0.90, green: 0.24, blue: 0.66),
  ])

  /// Fixed dark through middle gray to near-white, independent of color scheme.
  static let exposure = Gradient(colors: [
    Color(white: 0.06),
    Color(white: 0.48),
    Color(white: 0.96),
  ])
}

/// Reuses one canonical track drawing while mapping it onto either control axis.
private struct ColorAdjustmentSliderOrientedTrack: View {

  let orientation: ColorAdjustmentSlider.Orientation
  let gradient: Gradient
  let valueProgress: CGFloat
  let neutralProgress: CGFloat
  let edgeStretch: CGFloat

  var body: some View {
    GeometryReader { proxy in
      switch orientation {
      case .horizontal:
        ColorAdjustmentSliderTrack(
          gradient: gradient,
          valueProgress: valueProgress,
          neutralProgress: neutralProgress,
          edgeStretch: edgeStretch
        )

      case .vertical:
        // Rotating the canonical low-to-high track keeps gradient, marker,
        // active-range, and rubber-band geometry identical across axes.
        ColorAdjustmentSliderTrack(
          gradient: gradient,
          valueProgress: valueProgress,
          neutralProgress: neutralProgress,
          edgeStretch: edgeStretch
        )
        .frame(width: proxy.size.height, height: proxy.size.width)
        .rotationEffect(.degrees(-90))
        .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
      }
    }
  }
}

/// Draws the canonical horizontal gradient with neutral and current markers.
private struct ColorAdjustmentSliderTrack: View {

  let gradient: Gradient
  let valueProgress: CGFloat
  let neutralProgress: CGFloat
  let edgeStretch: CGFloat

  var body: some View {
    GeometryReader { proxy in
      let width = proxy.size.width
      let trackHeight: CGFloat = 8
      let lowerProgress = min(valueProgress, neutralProgress)
      let upperProgress = max(valueProgress, neutralProgress)
      let activeWidth = max((upperProgress - lowerProgress) * width, 1)
      let activeCenterOffset = ((lowerProgress + upperProgress) / 2 - 0.5) * width
      let markerInset: CGFloat = 1
      let valueX = min(
        max(valueProgress * width, markerInset), max(width - markerInset, markerInset))
      let neutralX = min(
        max(neutralProgress * width, markerInset),
        max(width - markerInset, markerInset)
      )
      let stretchScale = width > 0 ? 1 + abs(edgeStretch) / width : 1
      let stretchAnchor =
        edgeStretch < 0
        ? UnitPoint(x: 1, y: 0.5)
        : UnitPoint(x: 0, y: 0.5)

      ZStack {
        Capsule()
          .fill(
            LinearGradient(
              gradient: gradient,
              startPoint: .leading,
              endPoint: .trailing
            )
          )
          .frame(height: trackHeight)
          .opacity(0.48)

        LinearGradient(
          gradient: gradient,
          startPoint: .leading,
          endPoint: .trailing
        )
        .frame(height: trackHeight)
        .mask {
          Rectangle()
            .frame(width: activeWidth, height: trackHeight)
            .offset(x: activeCenterOffset)
        }
        .clipShape(Capsule())

        Capsule()
          .stroke(.white.opacity(0.14), lineWidth: 0.5)
          .frame(height: trackHeight)

        Capsule()
          .fill(.white.opacity(0.55))
          .frame(width: 1, height: trackHeight + 4)
          .position(x: neutralX, y: proxy.size.height / 2)

        Capsule()
          .fill(.white)
          .frame(width: 2, height: 14)
          .shadow(color: .black.opacity(0.6), radius: 1, y: 0.5)
          .position(x: valueX, y: proxy.size.height / 2)
      }
      .frame(width: width, height: proxy.size.height)
      .scaleEffect(x: stretchScale, y: 1, anchor: stretchAnchor)
    }
  }
}

#Preview("Color adjustment axes") {
  ColorAdjustmentSliderPreview()
    .preferredColorScheme(.dark)
}

#Preview("Vertical color adjustment axes") {
  ColorAdjustmentSliderVerticalPreview()
    .preferredColorScheme(.dark)
}

/// Owns independent sample values for exercising each intended slider scale.
private struct ColorAdjustmentSliderPreview: View {

  @State private var colorMixerValue = 24.0
  @State private var temperatureValue = -750.0
  @State private var tintValue = 18.0

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      ColorAdjustmentSliderPreviewAxis(
        title: "Color Mixer Hue",
        value: $colorMixerValue,
        range: ColorMixerFeature.BandCorrection.supportedRange,
        step: 1,
        gradient: Gradient(colors: [.purple, .red, .orange])
      )

      ColorAdjustmentSliderPreviewAxis(
        title: "Temperature",
        value: $temperatureValue,
        range: WhiteBalanceAdjustment.supportedTemperatureRange,
        step: WhiteBalanceAdjustment.temperatureStep,
        gradient: ColorAdjustmentSliderGradients.temperature
      )

      ColorAdjustmentSliderPreviewAxis(
        title: "Tint",
        value: $tintValue,
        range: WhiteBalanceAdjustment.supportedTintRange,
        step: WhiteBalanceAdjustment.tintStep,
        gradient: ColorAdjustmentSliderGradients.tint
      )
    }
    .padding(20)
    .frame(width: 390)
    .background(Color(uiColor: .systemBackground))
  }
}

/// Pairs one interactive preview slider with its live authored value.
private struct ColorAdjustmentSliderPreviewAxis: View {

  let title: LocalizedStringResource
  @Binding var value: Double
  let range: ClosedRange<Double>
  let step: Double
  let gradient: Gradient

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline, spacing: 12) {
        Text(title)
          .font(.caption)
          .foregroundStyle(.secondary)

        Spacer(minLength: 12)

        Text(
          value,
          format: .number
            .sign(strategy: .always(includingZero: false))
            .precision(.fractionLength(0))
        )
        .font(.caption)
        .monospacedDigit()
      }

      ColorAdjustmentSlider(
        value: $value,
        range: range,
        step: step,
        neutralValue: 0,
        gradient: gradient
      )
      .accessibilityLabel(Text(title))
      .accessibilityValue(
        Text(
          value,
          format: .number
            .sign(strategy: .always(includingZero: false))
            .precision(.fractionLength(0))
        )
      )
    }
  }
}

/// Exercises low-at-bottom behavior for each intended vertical slider scale.
private struct ColorAdjustmentSliderVerticalPreview: View {

  @State private var colorMixerValue = 24.0
  @State private var temperatureValue = -750.0
  @State private var tintValue = 18.0

  var body: some View {
    HStack(alignment: .top, spacing: 20) {
      ColorAdjustmentSliderPreviewVerticalAxis(
        title: "Hue",
        value: $colorMixerValue,
        range: ColorMixerFeature.BandCorrection.supportedRange,
        step: 1,
        gradient: Gradient(colors: [.purple, .red, .orange])
      )

      ColorAdjustmentSliderPreviewVerticalAxis(
        title: "Temperature",
        value: $temperatureValue,
        range: WhiteBalanceAdjustment.supportedTemperatureRange,
        step: WhiteBalanceAdjustment.temperatureStep,
        gradient: ColorAdjustmentSliderGradients.temperature
      )

      ColorAdjustmentSliderPreviewVerticalAxis(
        title: "Tint",
        value: $tintValue,
        range: WhiteBalanceAdjustment.supportedTintRange,
        step: WhiteBalanceAdjustment.tintStep,
        gradient: ColorAdjustmentSliderGradients.tint
      )
    }
    .padding(20)
    .frame(width: 390, height: 300)
    .background(Color(uiColor: .systemBackground))
  }
}

/// Pairs one vertical sample slider with its live authored value.
private struct ColorAdjustmentSliderPreviewVerticalAxis: View {

  let title: LocalizedStringResource
  @Binding var value: Double
  let range: ClosedRange<Double>
  let step: Double
  let gradient: Gradient

  var body: some View {
    VStack(spacing: 6) {
      Text(title)
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)

      ColorAdjustmentSlider(
        value: $value,
        range: range,
        step: step,
        neutralValue: 0,
        gradient: gradient,
        orientation: .vertical
      )
      .frame(height: 220)
      .accessibilityLabel(Text(title))
      .accessibilityValue(
        Text(
          value,
          format: .number
            .sign(strategy: .always(includingZero: false))
            .precision(.fractionLength(0))
        )
      )

      Text(
        value,
        format: .number
          .sign(strategy: .always(includingZero: false))
          .precision(.fractionLength(0))
      )
      .font(.caption2)
      .monospacedDigit()
    }
    .frame(maxWidth: .infinity)
  }
}
