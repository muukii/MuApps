import SwiftUI

/// Renders the light of the sky as it stands right now for `coordinate`.
struct SkyLightView: View, Animatable {

  let form: SkyLightForm
  let lightFrame: SkyLightFrame
  let clock: SkyClock
  /// Stays empty where no finger reaches the light.
  var fingers = SkyFingers()
  let coordinate: GeographicCoordinate
  let display: LightDisplay
  let isActive: Bool
  /// A day to play before the light follows `clock`.
  var passage: DayPassage?
  /// How much of the display's headroom daylight uses, from 0 to 1. Text over
  /// the light is SDR white at most, so it is only readable at 0.
  var headroomShare = 1.0

  nonisolated var animatableData: Double {
    get { headroomShare }
    set { headroomShare = newValue }
  }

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
          let sky = SkyEphemeris(
            date: passage?.playingDate(at: context.date) ?? clock.lightDate(at: context.date),
            coordinate: coordinate
          )

          SkyLightSurface(
            form: form,
            lightFrame: lightFrame,
            composition: SkyComposition(sky: sky, coordinate: coordinate, size: size),
            // The pattern belongs to today, wherever the ruler has moved the sky.
            pattern: SkyPattern(date: clock.present(at: context.date)),
            size: size,
            motionTime: reducesMotion ? 0 : clock.motionTime(at: context.date),
            exposure: LightExposure.exposure(
              availableHeadroom: 1 + (deviceHeadroom - 1) * Float(headroomShare),
              daylight: SkyPalette.daylight(sunAltitude: sky.sun.altitude)
            ),
            pulls: fingers.pulls(at: context.date)
          )
          .id([form.rawValue, lightFrame.rawValue, "\(passage != nil)"])
          .transition(.opacity)
        }
      }
      .animation(.smooth(duration: 0.8), value: form)
      .animation(.smooth(duration: 0.8), value: lightFrame)
      .animation(.smooth(duration: 0.8), value: passage)
      .ignoresSafeArea()
      #if DEBUG && os(iOS)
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
