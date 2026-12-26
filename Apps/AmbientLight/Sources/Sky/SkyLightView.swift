import SwiftUI

/// Renders the sun or moon as it stands right now for `coordinate`.
struct SkyLightView: View {

  let coordinate: GeographicCoordinate
  let isActive: Bool

  @Environment(\.deviceHeadroom) private var deviceHeadroom
  @Environment(\.accessibilityReduceMotion) private var reducesMotion
  @State private var clock = SkyClock()

  var body: some View {
    GeometryReader { geometry in
      TimelineView(
        // The bodies move less than a point per second, so without surface
        // motion one frame per second is enough.
        .animation(minimumInterval: reducesMotion ? 1 : 1.0 / 30, paused: !isActive)
      ) { context in
        SkyLightSurface(
          composition: SkyComposition(
            sky: SkyEphemeris(date: clock.skyDate(at: context.date), coordinate: coordinate),
            coordinate: coordinate,
            size: geometry.size
          ),
          size: geometry.size,
          motionTime: reducesMotion ? 0 : clock.elapsed(at: context.date),
          availableHeadroom: deviceHeadroom
        )
      }
    }
    #if DEBUG
    .overlay(alignment: .top) {
      if HDRReferencePatch.isEnabled {
        HDRReferencePatch()
          .padding(.top, 160)
      }
    }
    #endif
    .ignoresSafeArea()
    .allowedDynamicRange(.high)
    .accessibilityHidden(true)
  }
}

/// Draws one composition in extended-linear sRGB.
struct SkyLightSurface: View {

  let composition: SkyComposition
  let size: CGSize
  let motionTime: TimeInterval
  let availableHeadroom: Float

  var body: some View {
    Rectangle()
      .fill(.black)
      .colorEffect(shader)
      .drawingGroup(opaque: true, colorMode: .extendedLinear)
  }

  private var shader: Shader {
    // `dithersColor` stays off: it adds its noise in linear light, which lifts
    // black by up to 14/255 and would light up the edges of the display.
    ShaderLibrary.skyLight(
      .float2(size),
      .float(motionTime),
      .float2(composition.radius, composition.horizon),
      composition.sun.shaderArgument,
      composition.sun.color.shaderArgument,
      composition.moon.shaderArgument,
      composition.moon.color.shaderArgument,
      composition.moonLight.shaderArgument,
      .float(composition.moonTilt),
      .float2(composition.afterglow, composition.nightGlow),
      .color(LightExposure.color(availableHeadroom: availableHeadroom))
    )
  }
}

extension SkyComposition.Body {
  fileprivate var shaderArgument: Shader.Argument {
    .float4(Float(center.x), Float(center.y), intensity, horizonStrength)
  }
}

extension SIMD3<Float> {
  fileprivate var shaderArgument: Shader.Argument { .float3(x, y, z) }
}

#Preview("A Day in Tokyo") {
  @Previewable @State var hour = 16.4
  let tokyo = GeographicCoordinate(latitude: 35.7, longitude: 139.8)
  let midnight = Date(timeIntervalSince1970: 1_798_297_200)

  GeometryReader { geometry in
    SkyLightSurface(
      composition: SkyComposition(
        sky: SkyEphemeris(date: midnight.addingTimeInterval(hour * 3_600), coordinate: tokyo),
        coordinate: tokyo,
        size: geometry.size
      ),
      size: geometry.size,
      motionTime: 0,
      availableHeadroom: 1
    )
  }
  .ignoresSafeArea()
  .overlay(alignment: .bottom) {
    Slider(value: $hour, in: 0...24).padding(40)
  }
}
