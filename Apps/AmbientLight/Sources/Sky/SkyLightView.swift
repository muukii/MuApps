import SwiftUI

/// Renders the light of the sky as it stands right now for `coordinate`.
struct SkyLightView: View {

  let form: SkyLightForm
  let lightFrame: SkyLightFrame
  let motion: SkyLightMotion
  let coordinate: GeographicCoordinate
  let isActive: Bool

  @Environment(\.deviceHeadroom) private var deviceHeadroom
  @Environment(\.accessibilityReduceMotion) private var reducesMotion
  @State private var clock = SkyClock()

  var body: some View {
    GeometryReader { geometry in
      let insets = geometry.safeAreaInsets
      let size = lightFrame.lightSize(
        in: CGSize(
          width: geometry.size.width + insets.leading + insets.trailing,
          height: geometry.size.height + insets.top + insets.bottom
        ),
        safeAreaInsets: insets
      )

      TimelineView(
        // The sky alone changes too slowly to need more than a frame a second.
        .animation(minimumInterval: reducesMotion ? 1 : 1.0 / 30, paused: !isActive)
      ) { context in
        let sky = SkyEphemeris(date: clock.skyDate(at: context.date), coordinate: coordinate)

        SkyLightSurface(
          form: form,
          lightFrame: lightFrame,
          composition: SkyComposition(sky: sky, coordinate: coordinate, size: size),
          size: size,
          motionTime: reducesMotion ? 0 : clock.motionTime(at: context.date),
          exposure: LightExposure.exposure(
            availableHeadroom: deviceHeadroom,
            daylight: SkyPalette.daylight(sunAltitude: sky.sun.altitude)
          ),
          motion: motion
        )
        .id([form.rawValue, lightFrame.rawValue, motion.rawValue])
        .transition(.opacity)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .animation(.smooth(duration: 0.8), value: form)
      .animation(.smooth(duration: 0.8), value: lightFrame)
      .animation(.smooth(duration: 0.8), value: motion)
      .ignoresSafeArea()
    }
    #if DEBUG
    .overlay(alignment: .top) {
      if HDRReferencePatch.isEnabled {
        HDRReferencePatch()
          .padding(.top, 160)
      }
    }
    #endif
    .allowedDynamicRange(.high)
    .accessibilityHidden(true)
  }
}

/// Draws one composition in extended-linear sRGB.
struct SkyLightSurface: View {

  /// The moment of the motion the light starts from, and rests at when motion
  /// is reduced. Shared with the design study, so the two can be compared.
  private static let initialMotionTime: TimeInterval = 20

  let form: SkyLightForm
  let lightFrame: SkyLightFrame
  let composition: SkyComposition
  let size: CGSize
  let motionTime: TimeInterval
  let exposure: Float
  var motion = SkyLightMotion.ripples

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
    // black by up to 14/255. The shader dithers in steps of sRGB instead.
    Shader(
      function: form.shaderFunction,
      arguments: [
        .float2(size),
        .float(displayScale),
        .float(Self.initialMotionTime + motionTime),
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
        .float(capsuleFlag),
        .floatArray(composition.palette.stops.flatMap { [Float($0.x), Float($0.y), Float($0.z)] }),
        .float(exposure),
        .color(LightExposure.tag),
        .float(motion.shaderValue),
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

    SkyLightSurface(
      form: form,
      lightFrame: lightFrame,
      composition: SkyComposition(
        sky: SkyEphemeris(date: midnight.addingTimeInterval(hour * 3_600), coordinate: tokyo),
        coordinate: tokyo,
        size: size
      ),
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
