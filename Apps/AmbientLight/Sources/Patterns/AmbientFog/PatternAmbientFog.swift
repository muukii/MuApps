import SwiftUI

/// A diffuse candle light with calculated warmth and coherent, irregular flicker.
struct PatternAmbientFog: View {

  private let isActive: Bool
  @Binding private var isAdjustmentVisible: Bool
  @State private var parameters = CandleLightParameters()

  init(
    isActive: Bool = true,
    isAdjustmentVisible: Binding<Bool> = .constant(false)
  ) {
    self.isActive = isActive
    _isAdjustmentVisible = isAdjustmentVisible
  }

  var body: some View {
    Display(
      scene: .ambientFog,
      isActive: isActive,
      isAdjustmentVisible: $isAdjustmentVisible,
      matrixX: MatrixBinding($parameters.flickerAmount, range: 0...1),
      matrixY: MatrixBinding($parameters.brightness, range: 0...1)
    ) {
      CandleLightSurface(parameters: parameters, isActive: isActive)
    } settingsContent: {
      CandleLightSettings(parameters: $parameters)
    }
  }
}

/// Scene-local base temperature, relative brightness, and correlated flicker strength.
fileprivate struct CandleLightParameters {
  static let temperatureRange: ClosedRange<Float> = 1_600...2_800

  var temperatureKelvin: Float = 1_900
  var flickerAmount: Float = 0.5
  var brightness: Float = 0.75
}

/// Three controls for the physical color and the character of the light.
fileprivate struct CandleLightSettings: View {
  @Binding var parameters: CandleLightParameters

  var body: some View {
    Group {
      VStack(alignment: .leading, spacing: 12) {
        LabeledContent("Color Temperature") {
          Text("\(parameters.temperatureKelvin, format: .number.precision(.fractionLength(0)).grouping(.never)) K")
            .monospacedDigit()
        }
        Slider(
          value: $parameters.temperatureKelvin,
          in: CandleLightParameters.temperatureRange,
          step: 25
        )
        .accessibilityLabel("Color Temperature")
        .accessibilityValue(Text("\(parameters.temperatureKelvin, format: .number.precision(.fractionLength(0)).grouping(.never)) K"))
        .accessibilityIdentifier("candle.temperature")
      }

      VStack(alignment: .leading, spacing: 12) {
        LabeledContent("Flicker") {
          Text(parameters.flickerAmount, format: .percent.precision(.fractionLength(0)))
            .monospacedDigit()
        }
        Slider(value: $parameters.flickerAmount, in: 0...1)
          .accessibilityLabel("Flicker")
          .accessibilityIdentifier("candle.flicker")
      }

      VStack(alignment: .leading, spacing: 12) {
        LabeledContent("Brightness") {
          Text(parameters.brightness, format: .percent.precision(.fractionLength(0)))
            .monospacedDigit()
        }
        Slider(value: $parameters.brightness, in: 0...1)
          .accessibilityLabel("Brightness")
          .accessibilityIdentifier("candle.brightness")
      }
    }
  }
}

/// Renders in extended-linear sRGB so temperature and intensity stay colorimetric.
///
/// Warm blackbody colors can have a negative blue component in this working
/// space while remaining inside Display P3. Preserve that component until the
/// compositor converts to the display's color space. No gamma-space gain or
/// per-channel clipping is applied here.
fileprivate struct CandleLightSurface: View {
  let parameters: CandleLightParameters
  let isActive: Bool

  @Environment(\.deviceHeadroom) private var deviceHeadroom

  var body: some View {
    PhaseTimelineView(
      speed: 1,
      isActive: isActive && parameters.flickerAmount > 0 && parameters.brightness > 0,
      minimumInterval: 1.0 / 60.0
    ) { phase, size in
      Rectangle()
        .fill(.black)
        .colorEffect(makeShader(phase: phase, size: size))
        .drawingGroup(opaque: true, colorMode: .extendedLinear)
    }
  }

  private func makeShader(phase: Double, size: CGSize) -> Shader {
    var shader = ShaderLibrary.ambientFog(
      .float2(size),
      .float(phase),
      .float(parameters.temperatureKelvin),
      .float(parameters.flickerAmount),
      .float(parameters.brightness),
      .color(LightExposure.color(availableHeadroom: deviceHeadroom))
    )
    shader.dithersColor = true
    return shader
  }
}

#Preview("Candlelight") {
  PatternAmbientFog()
}
