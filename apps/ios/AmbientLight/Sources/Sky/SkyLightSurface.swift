import SwiftUI

/// Draws one composition in extended-linear sRGB, whose range beyond 0 and 1
/// carries the light's Display P3 colors and its brightness above white.
struct SkyLightSurface: View {

  let form: SkyLightForm
  let lightFrame: SkyLightFrame
  let composition: SkyComposition
  let pattern: SkyPattern
  let size: CGSize
  let motionTime: TimeInterval
  let exposure: Float

  @Environment(\.displayScale) private var displayScale

  var body: some View {
    Rectangle()
      .fill(.black)
      .colorEffect(shader)
      .drawingGroup(opaque: true, colorMode: .extendedLinear)
      .frame(width: size.width, height: size.height)
      .clipShape(outline)
  }

  private var outline: AnyShape {
    switch lightFrame {
    case .fullScreen: AnyShape(.rect)
    case .capsule: AnyShape(.capsule)
    }
  }

  private var capsuleFlag: Float {
    switch lightFrame {
    case .fullScreen: 0
    case .capsule: 1
    }
  }

  private var shader: Shader {
    // `dithersColor` stays off: it adds its noise in linear light, which lifts
    // black by up to 14/255. The shader dithers in steps of 8 bits instead.
    Shader(
      function: form.shaderFunction,
      arguments: [
        .float2(size),
        .float(displayScale),
        .float(SkyComposition.initialMotionTime + motionTime),
        .float(Float(pattern.day)),
        .float4(pattern.bends.x, pattern.bends.y, pattern.bends.z, pattern.strength),
        .float4(
          composition.sunDirection.x,
          composition.sunDirection.y,
          composition.sunFill,
          composition.sunHeight
        ),
        .float4(
          composition.moonDirection.x,
          composition.moonDirection.y,
          composition.moonFill,
          composition.moonFullness
        ),
        .float(composition.moonPresence),
        .float(composition.borderSpread),
        .float(capsuleFlag),
        .floatArray(composition.palette.stops.flatMap { [Float($0.x), Float($0.y), Float($0.z)] }),
        .float(exposure),
        .color(LightExposure.tag),
      ]
    )
  }
}

#Preview("A Day in Tokyo") {
  @Previewable @State var hour = 16.4
  @Previewable @State var form = SkyLightForm.edge
  @Previewable @State var lightFrame = SkyLightFrame.fullScreen
  let tokyo = GeographicCoordinate(latitude: 35.7, longitude: 139.8)
  let midnight = Date(timeIntervalSince1970: 1_798_297_200)

  GeometryReader { geometry in
    let size = lightFrame.lightSize(in: geometry.size, safeAreaInsets: EdgeInsets())
    let date = midnight.addingTimeInterval(hour * 3_600)

    SkyLightSurface(
      form: form,
      lightFrame: lightFrame,
      composition: SkyComposition(
        sky: SkyEphemeris(date: date, coordinate: tokyo),
        coordinate: tokyo,
        size: size
      ),
      pattern: SkyPattern(date: date, timeZone: TimeZone(identifier: "Asia/Tokyo")!),
      size: size,
      motionTime: 0,
      exposure: 1
    )
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
  .ignoresSafeArea()
  .overlay(alignment: .bottom) {
    VStack {
      Picker("Light", selection: $form) {
        ForEach(SkyLightForm.allCases) { Text($0.title).tag($0) }
      }
      .pickerStyle(.segmented)
      Picker("Frame", selection: $lightFrame) {
        ForEach(SkyLightFrame.allCases) { Text($0.title).tag($0) }
      }
      .pickerStyle(.segmented)
      Slider(value: $hour, in: 0...24)
    }
    .padding(40)
  }
}
