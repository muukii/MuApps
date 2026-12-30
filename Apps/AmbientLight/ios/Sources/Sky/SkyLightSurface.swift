import SwiftUI
import simd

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
  var pulls: [SkyPull] = []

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

  private var isCapsule: Bool {
    switch lightFrame {
    case .fullScreen: false
    case .capsule: true
    }
  }

  private var time: Float {
    Float(SkyComposition.initialMotionTime + motionTime)
  }

  private var bends: SIMD4<Float> {
    SIMD4(pattern.bends, pattern.strength)
  }

  /// For each pull, the place on the border that it reaches for, and the way that
  /// the border has come from there.
  private var pullValues: [Float] {
    let shorterSide = min(size.width, size.height)
    return pulls.flatMap { pull in
      let place = pull.place / shorterSide
      let border = SIMD2<Double>(
        SkyLightBorder(
          SIMD2<Float>(place),
          SIMD2(Float(size.width), Float(size.height)),
          form.hasLitSides,
          time,
          Float(pattern.day),
          bends,
          composition.sun,
          composition.moon,
          composition.moonPresence,
          composition.borderSpread,
          isCapsule
        )
      )
      let distance = simd_distance(place, border)
      // The farther away the finger is, the less the border gives way, up to 0.7
      // shorter sides.
      let stretch = distance > 0 ? 0.7 * tanh(distance / 0.7) / distance : 0
      let way = (place - border) * stretch * pull.strength
      return [Float(border.x), Float(border.y), Float(way.x), Float(way.y)]
    }
  }

  private var shader: Shader {
    let sun = composition.sun
    let moon = composition.moon
    // `dithersColor` stays off: it adds its noise in linear light, which lifts
    // black by up to 14/255. The shader dithers in steps of 8 bits instead.
    return Shader(
      function: form.shaderFunction,
      arguments: [
        .float2(size),
        .float(displayScale),
        .float(time),
        .float(Float(pattern.day)),
        .float4(bends.x, bends.y, bends.z, bends.w),
        .float4(sun.x, sun.y, sun.z, sun.w),
        .float4(moon.x, moon.y, moon.z, moon.w),
        .float(composition.moonPresence),
        .float(composition.borderSpread),
        .float(isCapsule ? 1 : 0),
        .floatArray(composition.palette.stops.flatMap { [Float($0.x), Float($0.y), Float($0.z)] }),
        .floatArray(pullValues),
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
