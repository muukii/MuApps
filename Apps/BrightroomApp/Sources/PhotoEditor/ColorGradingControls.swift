//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import BrightroomUI
import SwiftUI

/// The controls of the Color card's Color Grading group: a picker between two
/// layouts of the grading wheels, a button that resets the grading, and the
/// layout.
///
/// 3-Way shows a wheel and a luminance slider for each of shadows, midtones
/// and highlights, then Blending and Balance; Global shows one wheel for the
/// whole image and its luminance. The picker chooses only what shows: both
/// layouts edit the same grading. A wheel takes a pointer and, through Full
/// Keyboard Access, the arrow keys (`ColorGradingWheel.Interaction.pointer`),
/// and a double-click on it or its context menu resets its range.
struct ColorGradingControls: View {

  enum Mode: Hashable {
    case threeWay
    case global
  }

  private static let threeWayRanges: [ColorGradingFeature.Range] = [.shadows, .midtones, .highlights]
  private static let luminanceRange: ClosedRange<Double> = -100...100

  private let grading: ColorGradingFeature
  private let isLoaded: Bool
  private let onModeChange: (Mode) -> Void
  private let onChange: (ColorGradingFeature) -> Void
  private let onEnd: (ColorGradingFeature) -> Void
  private let onDeferredEnd: () -> Void
  private let onReset: () -> Void

  @State private var mode: Mode

  /// The layout starts as `mode`, or with nil as `initialMode(for:)` gives
  /// it, and `onModeChange` reports the layout the controls show, as they
  /// first show and at each change, so controls built again can start from
  /// it.
  ///
  /// The editing callbacks follow `AdjustmentSlider`'s and
  /// `ColorGradingWheel`'s: `onChange` previews a grading in progress, `onEnd`
  /// ends an operation with its grading, and `onDeferredEnd` ends, without a
  /// value, a key step that focus or the window left, or a wheel's drag that
  /// ended without its end. A wheel's reset ends an operation of its own with
  /// the reset grading. The reset button calls `onReset`, which returns the
  /// whole grading to neutral.
  init(
    grading: ColorGradingFeature,
    mode: Mode?,
    isLoaded: Bool,
    onModeChange: @escaping (Mode) -> Void,
    onChange: @escaping (ColorGradingFeature) -> Void,
    onEnd: @escaping (ColorGradingFeature) -> Void,
    onDeferredEnd: @escaping () -> Void,
    onReset: @escaping () -> Void
  ) {
    self.grading = grading
    self.isLoaded = isLoaded
    self.onModeChange = onModeChange
    self.onChange = onChange
    self.onEnd = onEnd
    self.onDeferredEnd = onDeferredEnd
    self.onReset = onReset
    self._mode = State(initialValue: mode ?? Self.initialMode(for: grading))
  }

  /// Global when only the global correction is set; otherwise 3-Way.
  static func initialMode(for grading: ColorGradingFeature) -> Mode {
    var ranges = grading
    ranges.global = .init()
    if grading.global != .init(), ranges == .init() {
      return .global
    }
    return .threeWay
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        modePicker

        Button {
          onReset()
        } label: {
          // A borderless button is otherwise only as large as its glyph.
          Label {
            Text("Reset", bundle: #bundle, comment: "Resets adjustments to neutral: all of them, one section's, the color grading, or one color grading wheel's.")
          } icon: {
            Image(systemName: "arrow.counterclockwise")
          }
          .frame(width: 24, height: 24)
          .contentShape(Rectangle())
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .help(String(localized: "Reset", bundle: #bundle, comment: "Resets adjustments to neutral: all of them, one section's, the color grading, or one color grading wheel's."))
        .disabled(grading == ColorGradingFeature() || isLoaded == false)
      }

      switch mode {
      case .threeWay:
        threeWay
      case .global:
        global
      }
    }
    .onChange(of: mode, initial: true) { _, mode in
      onModeChange(mode)
    }
  }

  /// Full width: a pop-up button keeps to its content's width unless its
  /// sizing is flexible.
  private var modePicker: some View {
    Picker(AdjustmentSection.colorGradingTitle, selection: $mode) {
      Text("3-Way", bundle: #bundle, comment: "The Color Grading layout with a wheel for each of shadows, midtones and highlights.")
        .tag(Mode.threeWay)
      Text("Global", bundle: #bundle, comment: "The color grading of the whole photo: the Color Grading layout with one wheel, and that wheel's name.")
        .tag(Mode.global)
    }
    .pickerStyle(.menu)
    .labelsHidden()
    .buttonSizing(.flexible)
    .frame(maxWidth: .infinity)
  }

  private var threeWay: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .top, spacing: 8) {
        ForEach(Self.threeWayRanges) { range in
          VStack(spacing: 4) {
            wheel(for: range)
              .aspectRatio(1, contentMode: .fit)

            Text(Self.title(of: range))
              .font(.subheadline)
              .foregroundStyle(.secondary)
              .accessibilityHidden(true)

            AdjustmentSlider(
              value: grading[range].luminance,
              range: Self.luminanceRange,
              neutralValue: 0,
              track: .plain,
              isEnabled: isLoaded,
              accessibilityLabel: Self.luminanceTitle(of: range),
              accessibilityIdentifier: "image-editor.grading.\(range.rawValue).luminance",
              valueDescription: AdjustmentSection.Unit.percent.text(for:),
              onChange: { onChange(changing(luminanceOf: range, to: $0)) },
              onEnd: { onEnd(changing(luminanceOf: range, to: $0)) },
              onDeferredEnd: onDeferredEnd
            )
            .controlSize(.mini)
            .frame(height: 20)
            // As in `AdjustmentRow`: SwiftUI also sets the slider's enabled
            // state from the environment.
            .disabled(isLoaded == false)
          }
          .frame(maxWidth: .infinity)
        }
      }

      ForEach(AdjustmentSection.gradingAxes) { axis in
        AdjustmentRow(
          axis: axis,
          of: grading,
          isEnabled: isLoaded,
          accessibilityIdentifier: "image-editor.grading.\(axis.id)",
          onChange: onChange,
          onEnd: onEnd,
          onDeferredEnd: onDeferredEnd
        )
      }
    }
  }

  private var global: some View {
    VStack(alignment: .leading, spacing: 8) {
      wheel(for: .global)
        .frame(width: 120, height: 120)
        .frame(maxWidth: .infinity)

      AdjustmentRow(
        title: Self.luminanceTitle(of: .global),
        value: grading.global.luminance,
        range: Self.luminanceRange,
        neutralValue: 0,
        track: .plain,
        unit: .percent,
        isEnabled: isLoaded,
        accessibilityIdentifier: "image-editor.grading.global.luminance",
        onChange: { onChange(changing(luminanceOf: .global, to: $0)) },
        onEnd: { onEnd(changing(luminanceOf: .global, to: $0)) },
        onDeferredEnd: onDeferredEnd
      )
    }
  }

  private func wheel(for range: ColorGradingFeature.Range) -> some View {
    ColorGradingWheel(
      correction: grading[range],
      rangeName: Self.title(of: range),
      hueLabel: String(localized: "Hue", bundle: #bundle, comment: "What VoiceOver reads for a color grading wheel's hue."),
      saturationLabel: String(localized: "Saturation", bundle: #bundle, comment: "Color saturation: the inspector's slider of the photo's, and what VoiceOver reads for a color grading wheel's."),
      interaction: .pointer,
      onChange: { onChange(changing(range, to: $0)) },
      onEnd: { onEnd(changing(range, to: $0)) },
      onDeferredEnd: { onDeferredEnd() }
    )
    .disabled(isLoaded == false)
    .contextMenu {
      Button {
        onEnd(changing(range, to: .init()))
      } label: {
        Text("Reset", bundle: #bundle, comment: "Resets adjustments to neutral: all of them, one section's, the color grading, or one color grading wheel's.")
      }
      .disabled(grading[range] == .init() || isLoaded == false)
    }
  }

  /// The grading with `range`'s correction replaced.
  private func changing(
    _ range: ColorGradingFeature.Range,
    to correction: ColorGradingFeature.Correction
  ) -> ColorGradingFeature {
    var next = grading
    next[range] = correction
    return next
  }

  private func changing(
    luminanceOf range: ColorGradingFeature.Range,
    to luminance: Double
  ) -> ColorGradingFeature {
    var next = grading
    next[range].luminance = luminance
    return next
  }

  /// The range's name, under its wheel and as VoiceOver names the wheel.
  private static func title(of range: ColorGradingFeature.Range) -> String {
    switch range {
    case .shadows:
      return String(localized: "Shadows", bundle: #bundle, comment: "The photo's dark tones: the inspector's slider that lifts or deepens them, and the color grading wheel of them.")
    case .midtones:
      return String(localized: "Midtones", bundle: #bundle, comment: "The color grading wheel of the photo's middle tones.")
    case .highlights:
      return String(localized: "Highlights", bundle: #bundle, comment: "The photo's bright tones: the inspector's slider that recovers them, and the color grading wheel of them.")
    case .global:
      return String(localized: "Global", bundle: #bundle, comment: "The color grading of the whole photo: the Color Grading layout with one wheel, and that wheel's name.")
    }
  }

  /// The title of `range`'s luminance slider, whole, so that no label is
  /// composed from words in one language's order. The Global layout shows its
  /// one slider as Luminance.
  private static func luminanceTitle(of range: ColorGradingFeature.Range) -> String {
    switch range {
    case .shadows:
      return String(localized: "Shadows Luminance", bundle: #bundle, comment: "What VoiceOver reads for the luminance slider under the Shadows color grading wheel.")
    case .midtones:
      return String(localized: "Midtones Luminance", bundle: #bundle, comment: "What VoiceOver reads for the luminance slider under the Midtones color grading wheel.")
    case .highlights:
      return String(localized: "Highlights Luminance", bundle: #bundle, comment: "What VoiceOver reads for the luminance slider under the Highlights color grading wheel.")
    case .global:
      return String(localized: "Luminance", bundle: #bundle, comment: "The luminance slider under the color grading wheel of the whole photo.")
    }
  }
}
