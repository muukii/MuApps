//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import SwiftUI

extension ColorMixerFeature.Band {
  fileprivate var title: LocalizedStringResource {
    switch self {
    case .red: "Red"
    case .orange: "Orange"
    case .yellow: "Yellow"
    case .green: "Green"
    case .aqua: "Aqua"
    case .blue: "Blue"
    case .purple: "Purple"
    case .magenta: "Magenta"
    }
  }

  fileprivate var swatchColor: Color {
    switch self {
    case .red: Color(red: 0.95, green: 0.20, blue: 0.18)
    case .orange: Color(red: 1.00, green: 0.49, blue: 0.10)
    case .yellow: Color(red: 0.96, green: 0.80, blue: 0.12)
    case .green: Color(red: 0.24, green: 0.72, blue: 0.30)
    case .aqua: Color(red: 0.16, green: 0.74, blue: 0.72)
    case .blue: Color(red: 0.18, green: 0.48, blue: 0.96)
    case .purple: Color(red: 0.55, green: 0.30, blue: 0.90)
    case .magenta: Color(red: 0.91, green: 0.25, blue: 0.64)
    }
  }

  fileprivate var hueTrackGradient: Gradient {
    switch self {
    case .red:
      Gradient(colors: [
        Self.magenta.swatchColor, swatchColor, Self.orange.swatchColor,
      ])
    case .orange:
      Gradient(colors: [
        Self.red.swatchColor, swatchColor, Self.yellow.swatchColor,
      ])
    case .yellow:
      Gradient(colors: [
        Self.orange.swatchColor, swatchColor, Self.green.swatchColor,
      ])
    case .green:
      Gradient(colors: [
        Self.yellow.swatchColor, swatchColor, Self.aqua.swatchColor,
      ])
    case .aqua:
      Gradient(colors: [
        Self.green.swatchColor, swatchColor, Self.blue.swatchColor,
      ])
    case .blue:
      Gradient(colors: [
        Self.aqua.swatchColor, swatchColor, Self.purple.swatchColor,
      ])
    case .purple:
      Gradient(colors: [
        Self.blue.swatchColor, swatchColor, Self.magenta.swatchColor,
      ])
    case .magenta:
      Gradient(colors: [
        Self.purple.swatchColor, swatchColor, Self.red.swatchColor,
      ])
    }
  }

  fileprivate var saturationTrackGradient: Gradient {
    Gradient(stops: [
      .init(color: Color(white: 0.48), location: 0),
      .init(color: swatchColor.opacity(0.72), location: 0.5),
      .init(color: swatchColor, location: 1),
    ])
  }

  fileprivate var luminanceTrackGradient: Gradient {
    Gradient(colors: [.black, swatchColor, .white])
  }

  fileprivate var adjustmentKeyPath:
    WritableKeyPath<ColorMixerFeature.Bands, ColorMixerFeature.BandCorrection>
  {
    switch self {
    case .red: \.red
    case .orange: \.orange
    case .yellow: \.yellow
    case .green: \.green
    case .aqua: \.aqua
    case .blue: \.blue
    case .purple: \.purple
    case .magenta: \.magenta
    }
  }
}

/// Authors the production eight-band Color Mixer adjustment.
struct ColorMixerControls: View {

  @Binding var adjustment: ColorMixerFeature.Bands
  @State private var selectedBand: ColorMixerFeature.Band = .red

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      ColorMixerHeader(
        isResetDisabled: adjustment.isIdentity,
        onReset: reset
      )

      HStack(alignment: .top, spacing: 10) {
        ColorMixerBandColumn(
          selection: $selectedBand,
          editedBands: Set(
            ColorMixerFeature.Band.allCases.filter {
              adjustment[$0].isIdentity == false
            }
          )
        )

        ColorMixerBandControls(
          band: selectedBand,
          adjustment: $adjustment[
            dynamicMember: selectedBand.adjustmentKeyPath
          ]
        )
      }
    }
  }

  private func reset() {
    adjustment = .neutral
  }
}

/// Keeps the control title, pipeline position, and global reset together.
private struct ColorMixerHeader: View {

  let isResetDisabled: Bool
  let onReset: @MainActor @Sendable () -> Void

  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 3) {
        Text("Color Mixer")
          .font(.caption.weight(.semibold))
          .tracking(0.8)
          .foregroundStyle(.secondary)

        Text("Before Look")
          .font(.caption2)
          .foregroundStyle(.secondary)
      }

      Spacer(minLength: 12)

      Button("Reset", action: onReset)
        .font(.caption)
        .disabled(isResetDisabled)
        .accessibilityIdentifier("color-mixer-reset")
    }
  }
}

/// Keeps the compact palette and selected-band name in one leading column.
private struct ColorMixerBandColumn: View {

  @Binding var selection: ColorMixerFeature.Band
  let editedBands: Set<ColorMixerFeature.Band>

  var body: some View {
    ColorMixerBandSelector(
      selection: $selection,
      editedBands: editedBands
    )
    .frame(width: ColorMixerVerticalLayout.paletteWidth)
  }
}

/// Selects one fixed color family in a two-column palette.
private struct ColorMixerBandSelector: View {

  @Binding var selection: ColorMixerFeature.Band
  let editedBands: Set<ColorMixerFeature.Band>

  var body: some View {
    LazyVGrid(
      columns: ColorMixerVerticalLayout.paletteColumns,
      spacing: 0
    ) {
      ForEach(ColorMixerFeature.Band.allCases) { band in
        ColorMixerBandButton(
          band: band,
          isSelected: selection == band,
          isEdited: editedBands.contains(band),
          onSelect: { selection = band }
        )
      }
    }
    .frame(width: ColorMixerVerticalLayout.paletteWidth)
    .accessibilityElement(children: .contain)
  }
}

/// Gives a compact swatch a full-height button target and explicit semantics.
private struct ColorMixerBandButton: View {

  let band: ColorMixerFeature.Band
  let isSelected: Bool
  let isEdited: Bool
  let onSelect: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: onSelect) {
      ZStack(alignment: .bottomTrailing) {
        Circle()
          .fill(band.swatchColor)
          .frame(width: 24, height: 24)
          .overlay {
            Circle()
              .stroke(.black.opacity(0.24), lineWidth: 0.5)
          }
          .padding(4)
          .overlay {
            Circle()
              .stroke(
                isSelected ? Color.primary : Color.clear,
                lineWidth: 2
              )
              .frame(width: 32, height: 32)
          }

        if isEdited {
          Circle()
            .fill(.primary)
            .frame(width: 5, height: 5)
            .overlay {
              Circle().stroke(.black.opacity(0.45), lineWidth: 0.5)
            }
            .offset(x: 1, y: 1)
        }
      }
      .frame(maxWidth: .infinity, minHeight: 44)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(band.title))
    .accessibilityValue(isEdited ? Text("Edited") : Text("Neutral"))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier("color-mixer-band-\(band.rawValue)")
  }
}

/// Edits the three axes belonging only to the selected color family.
private struct ColorMixerBandControls: View {

  let band: ColorMixerFeature.Band
  @Binding var adjustment: ColorMixerFeature.BandCorrection

  var body: some View {
    HStack(alignment: .top, spacing: 6) {

      ColorMixerAxisControl(
        title: "Hue",
        value: $adjustment.hue,
        trackGradient: band.hueTrackGradient,
        accessibilityIdentifier: "color-mixer-hue-slider"
      )

      ColorMixerAxisControl(
        title: "Sat",
        value: $adjustment.saturation,
        trackGradient: band.saturationTrackGradient,
        accessibilityIdentifier: "color-mixer-saturation-slider"
      )

      ColorMixerAxisControl(
        title: "Lum",
        value: $adjustment.luminance,
        trackGradient: band.luminanceTrackGradient,
        accessibilityIdentifier: "color-mixer-luminance-slider"
      )
    }
  }
}

/// Aligns one localized axis label, vertical slider, and signed value.
private struct ColorMixerAxisControl: View {

  let title: LocalizedStringResource
  @Binding var value: Double
  let trackGradient: Gradient
  let accessibilityIdentifier: String

  var body: some View {
    VStack(spacing: 6) {
      Text(title)
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)

      ColorAdjustmentSlider(
        value: $value,
        range: -100...100,
        step: 1,
        neutralValue: 0,
        gradient: trackGradient,
        orientation: .vertical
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
      .accessibilityIdentifier(accessibilityIdentifier)

      Text(
        value,
        format: .number
          .sign(strategy: .always(includingZero: false))
          .precision(.fractionLength(0))
      )
      .font(.caption2)
      .monospacedDigit()
      .foregroundStyle(.primary)
    }
    .frame(maxWidth: .infinity)
  }
}

/// Shared dimensions for the compact palette-plus-three-sliders layout.
private struct ColorMixerVerticalLayout {

  static let paletteColumns = [
    GridItem(.fixed(44), spacing: 0),
    GridItem(.fixed(44), spacing: 0),
  ]
  static let paletteWidth: CGFloat = 88
  static let sliderLength: CGFloat = 176
}

#Preview("Neutral and Edited") {
  ColorMixerPreviewHost()
    .preferredColorScheme(.dark)
}

/// Owns sample state so every standalone Preview control remains interactive.
private struct ColorMixerPreviewHost: View {

  @State private var neutralValue = ColorMixerFeature.Bands.neutral
  @State private var editedValue: ColorMixerFeature.Bands = {
    var value = ColorMixerFeature.Bands.neutral
    value[.orange] = .init(hue: 12, saturation: 24, luminance: -8)
    value[.blue] = .init(hue: -16, saturation: 18, luminance: 6)
    return value
  }()

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 28) {
        ColorMixerPreviewExample(title: "Neutral", adjustment: $neutralValue)
        Divider()
        ColorMixerPreviewExample(title: "Edited", adjustment: $editedValue)
      }
      .padding(20)
    }
    .frame(width: 390, height: 620)
    .background(Color(uiColor: .systemBackground))
  }
}

/// Labels one Preview state without changing the production control surface.
private struct ColorMixerPreviewExample: View {

  let title: LocalizedStringResource
  @Binding var adjustment: ColorMixerFeature.Bands

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title)
        .font(.caption2)
        .foregroundStyle(.tertiary)

      ColorMixerControls(adjustment: $adjustment)
    }
  }
}
