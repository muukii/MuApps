import SwiftUI

/// Renders the light of the sky as it stands right now for `coordinate`.
struct SkyLightView: View {

  let form: SkyLightForm
  let lightFrame: SkyLightFrame
  let clock: SkyClock
  let coordinate: GeographicCoordinate
  let display: LightDisplay
  let isActive: Bool

  @Environment(\.deviceHeadroom) private var deviceHeadroom
  @Environment(\.accessibilityReduceMotion) private var reducesMotion

  var body: some View {
    let size = lightFrame.lightSize(in: display.size, safeAreaInsets: display.safeAreaInsets)

    // The light is as large as the display. Laid out by itself, it would overflow
    // the safe area and be centered in that instead of on the display.
    Color.clear
      .overlay {
        TimelineView(
          .animation(minimumInterval: 1.0 / 30, paused: !isActive)
        ) { context in
          let sky = SkyEphemeris(date: clock.lightDate(at: context.date), coordinate: coordinate)

          SkyLightSurface(
            form: form,
            lightFrame: lightFrame,
            composition: SkyComposition(sky: sky, coordinate: coordinate, size: size),
            // The pattern belongs to today, wherever the ruler has moved the sky.
            pattern: SkyPattern(date: clock.present(at: context.date)),
            size: size,
            motionTime: reducesMotion ? 0 : clock.motionTime(at: context.date),
            exposure: LightExposure.exposure(
              availableHeadroom: deviceHeadroom,
              daylight: SkyPalette.daylight(sunAltitude: sky.sun.altitude)
            )
          )
          .id([form.rawValue, lightFrame.rawValue])
          .transition(.opacity)
        }
      }
      .animation(.smooth(duration: 0.8), value: form)
      .animation(.smooth(duration: 0.8), value: lightFrame)
      .ignoresSafeArea()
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
