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
      .colorEffect(fieldShader)
      .frame(width: cells.width / displayScale, height: cells.height / displayScale)
      .frame(width: size.width, height: size.height, alignment: .topLeading)
      // Only a layer keeps the few cells. SwiftUI would calculate a view that is just
      // scaled up for every pixel.
      .layerEffect(lightShader, maxSampleOffset: size)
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

  /// How many places the field is calculated for, each in one pixel of the layer. Even
  /// the sharpest border is far wider than one of 150 cells across the shorter side.
  private var cells: CGSize {
    let pixels = min(size.width, size.height) * displayScale
    let scale = displayScale * min(1, 150 / pixels)
    return CGSize(
      width: max((size.width * scale).rounded(), 2),
      height: max((size.height * scale).rounded(), 2)
    )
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

  /// For each pull, the place on the border that it reaches for, the way that the
  /// border has come from there, and how far the light behind trails to the left of it.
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
      let left = distance > 0 ? SIMD2(border.y - place.y, place.x - border.x) / distance : .zero
      let trail = 0.35 * tanh(simd_dot(pull.trail / shorterSide, left) / 0.35)
      return [border.x, border.y, way.x, way.y, trail].map { Float($0) }
    }
  }

  private var lights: [Float] {
    let stops = composition.palette.stops.flatMap { [Float($0.x), Float($0.y), Float($0.z)] }
    return Array(unsafeUninitializedCapacity: stops.count) { lights, count in
      SkyLightColors(stops, exposure, lights.baseAddress!)
      count = stops.count
    }
  }

  private var fieldShader: Shader {
    let sun = composition.sun
    let moon = composition.moon
    return Shader(
      function: form.fieldFunction,
      arguments: [
        .float2(cells),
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
        .floatArray(pullValues),
      ]
    )
  }

  // `dithersColor` stays off: it adds its noise in linear light, which lifts black by
  // up to 14/255. The shader dithers in steps of 8 bits instead.
  private var lightShader: Shader {
    ShaderLibrary.skyLight(
      .float2(cells),
      .float2(size),
      .float(displayScale),
      .floatArray(lights),
      .color(LightExposure.tag)
    )
  }
}

#if os(iOS)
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
#endif
