import SwiftUI

/// Places the weather at the lower leading corner of the display, for the time
/// that the light shows, and its credit in the corner across.
struct WeatherOverlay: View {

  let forecast: WeatherForecast
  let clock: SkyClock
  let coordinate: GeographicCoordinate
  let display: LightDisplay

  var body: some View {
    TimelineView(.everyMinute) { context in
      // A stored forecast can reach back into the past, which has no weather here.
      if clock.shift > 0 || !clock.isShifted, let day = WeatherDay(
        forecast: forecast,
        start: clock.skyDate(at: context.date),
        coordinate: coordinate
      ) {
        VStack(alignment: .leading, spacing: 15) {
          WeatherLine(day: day, startsNow: !clock.isShifted)
            // Wider, the line would reach from the shadow far into the light.
            .frame(maxWidth: 420)
          // In a row of its own, or it would touch the last time beside it.
          WeatherCredit()
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(margins)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .opacity(opacity(at: day.start))
        // A phone on its side has no room for more.
        .dynamicTypeSize(...(display.size.height < 500 ? .xxxLarge : .accessibility3))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  /// By night a full white would be the brightest thing in the room.
  private func opacity(at date: Date) -> Double {
    let sky = SkyEphemeris(date: date, coordinate: coordinate)
    return 0.8 + 0.2 * SkyPalette.daylight(sunAltitude: sky.sun.altitude)
  }

  private var isLarge: Bool {
    min(display.size.width, display.size.height) >= 600
  }

  private var margins: EdgeInsets {
    let side: CGFloat = isLarge ? 48 : 28
    return EdgeInsets(
      top: 0,
      // Clears the camera of a phone on its side.
      leading: max(side, display.safeAreaInsets.leading + 12),
      bottom: isLarge ? 20 : 14,
      trailing: max(side, display.safeAreaInsets.trailing + 12)
    )
  }
}
