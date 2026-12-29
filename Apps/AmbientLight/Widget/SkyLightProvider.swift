import SwiftUI
import WidgetKit

nonisolated struct SkyLightEntry: TimelineEntry {
  let date: Date
  /// The light as a picture, or `nil` while there is none yet.
  let light: CGImage?
  let scale: CGFloat
  let summary: LocalizedStringResource
}

/// Draws the light of the coming hours ahead of time.
///
/// WidgetKit stores each view it is given, and cannot store one that has a
/// custom shader: the whole timeline then fails. So the widget shows pictures.
nonisolated struct SkyLightProvider: TimelineProvider {

  /// How long one picture stays. The sun moves by at most 2.5° in this time.
  private static let step: TimeInterval = 10 * 60
  /// Pictures in one timeline, after which WidgetKit asks for the next hour.
  private static let count = 6
  /// Pixels per point. The CPU draws every pixel, and an extension has only
  /// about 30 MB of memory. The light has no detail that a single pixel per
  /// point would lose.
  private static let scale: CGFloat = 1

  func placeholder(in context: Context) -> SkyLightEntry {
    SkyLightEntry(date: .now, light: nil, scale: 1, summary: "Dusklit")
  }

  func getSnapshot(in context: Context, completion: @escaping @Sendable (SkyLightEntry) -> Void) {
    let size = context.displaySize
    Task { @MainActor in
      completion(Self.entry(at: .now, sky: Self.sharedSky(), size: size))
    }
  }

  func getTimeline(
    in context: Context,
    completion: @escaping @Sendable (Timeline<SkyLightEntry>) -> Void
  ) {
    let size = context.displaySize
    Task { @MainActor in
      let sky = Self.sharedSky()
      let start = Date.now
      let entries = (0..<Self.count).map { index in
        autoreleasepool {
          Self.entry(
            at: start.addingTimeInterval(Double(index) * Self.step),
            sky: sky, size: size
          )
        }
      }
      completion(Timeline(entries: entries, policy: .after(start + Double(Self.count) * Self.step)))
    }
  }

  private static func sharedSky() -> SharedSky {
    UserDefaults(suiteName: SharedSky.appGroup).map(SharedSky.init(from:))
      ?? SharedSky(form: .edge, coordinate: nil)
  }

  @MainActor
  private static func entry(
    at date: Date, sky shared: SharedSky, size: CGSize
  ) -> SkyLightEntry {
    let coordinate = shared.coordinate ?? .estimated(for: .current, at: date)
    let sky = SkyEphemeris(date: date, coordinate: coordinate)
    return SkyLightEntry(
      date: date,
      light: SkyLightPicture.draw(
        form: shared.form, sky: sky, coordinate: coordinate, pattern: SkyPattern(date: date),
        size: size, scale: scale
      ),
      scale: scale,
      summary: SkyMoment(sky: sky).summary(sky: sky)
    )
  }
}
