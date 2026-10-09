import MediaAccessibility
import SwiftUI

/// A single candle flame: nearly steady in still air, flickering and dipping
/// when the air around it moves.
struct PatternCandle: View {

  private let isActive: Bool
  @Binding private var isAdjustmentVisible: Bool
  @State private var parameters = CandleParameters()

  init(
    isActive: Bool = true,
    isAdjustmentVisible: Binding<Bool> = .constant(false)
  ) {
    self.isActive = isActive
    _isAdjustmentVisible = isAdjustmentVisible
  }

  var body: some View {
    Display(
      scene: .candle,
      isActive: isActive,
      isAdjustmentVisible: $isAdjustmentVisible,
      matrixX: MatrixBinding($parameters.draft, range: 0...1),
      matrixY: MatrixBinding($parameters.glowSize, range: CandleParameters.glowSizeRange)
    ) {
      CandleSurface(parameters: parameters, isActive: isActive)
    } settingsContent: {
      CandleSettings(parameters: $parameters)
    }
  }
}

/// Scene-local flame color, air movement, and size of its pool of light.
fileprivate struct CandleParameters {
  static let temperatureRange: ClosedRange<Float> = 1_600...2_800
  static let glowSizeRange: ClosedRange<Float> = 0.6...1.4

  var temperatureKelvin: Float = 1_850
  var draft: Float = 0.5
  var glowSize: Float = 1
}

fileprivate struct CandleSettings: View {
  @Binding var parameters: CandleParameters

  var body: some View {
    Group {
      VStack(alignment: .leading, spacing: 12) {
        LabeledContent("Color Temperature") {
          Text("\(parameters.temperatureKelvin, format: .number.precision(.fractionLength(0)).grouping(.never)) K")
            .monospacedDigit()
        }
        Slider(
          value: $parameters.temperatureKelvin,
          in: CandleParameters.temperatureRange,
          step: 25
        )
        .accessibilityLabel("Color Temperature")
        .accessibilityValue(Text("\(parameters.temperatureKelvin, format: .number.precision(.fractionLength(0)).grouping(.never)) K"))
        .accessibilityIdentifier("flame.temperature")
      }

      VStack(alignment: .leading, spacing: 12) {
        LabeledContent("Draft") {
          Text(parameters.draft, format: .percent.precision(.fractionLength(0)))
            .monospacedDigit()
        }
        Slider(value: $parameters.draft, in: 0...1)
          .accessibilityLabel("Draft")
          .accessibilityIdentifier("flame.draft")
      }

      VStack(alignment: .leading, spacing: 12) {
        LabeledContent("Glow Size") {
          Text(parameters.glowSize, format: .percent.precision(.fractionLength(0)))
            .monospacedDigit()
        }
        Slider(value: $parameters.glowSize, in: CandleParameters.glowSizeRange)
          .accessibilityLabel("Glow Size")
          .accessibilityIdentifier("flame.glowSize")
      }
    }
  }
}

/// Samples the flame once per frame and lets the shader spread its light.
///
/// Rendering happens in extended-linear sRGB so the Planckian color and the
/// exposure stay linear, as in Amber Fog.
fileprivate struct CandleSurface: View {
  let parameters: CandleParameters
  let isActive: Bool

  @Environment(\.deviceHeadroom) private var deviceHeadroom
  @State private var limitsFlashing = MADimFlashingLightsEnabled()

  var body: some View {
    PhaseTimelineView(
      speed: 1,
      isActive: isActive,
      minimumInterval: 1.0 / 60.0
    ) { phase, size in
      Rectangle()
        .fill(.black)
        .colorEffect(makeShader(phase: phase, size: size))
        .drawingGroup(opaque: true, colorMode: .extendedLinear)
    }
    .onReceive(
      NotificationCenter.default.publisher(
        for: Notification.Name(kMADimFlashingLightsChangedNotification as String)
      )
    ) { _ in
      limitsFlashing = MADimFlashingLightsEnabled()
    }
  }

  private func makeShader(phase: Double, size: CGSize) -> Shader {
    let flame = CandleFlame(draft: parameters.draft, limitsFlashing: limitsFlashing)
    let sample = flame.sample(at: phase)
    var shader = ShaderLibrary.candleFlame(
      .float2(size),
      .float(parameters.temperatureKelvin + sample.warmthOffset),
      .float(sample.intensity / CandleFlame.maximumIntensity),
      .float2(CGFloat(sample.sway.x), CGFloat(sample.sway.y)),
      .float(parameters.glowSize),
      .color(LightExposure.color(availableHeadroom: deviceHeadroom))
    )
    shader.dithersColor = true
    return shader
  }
}

#Preview("Candle") {
  PatternCandle()
}
