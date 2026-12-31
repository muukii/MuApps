import Foundation
import Observation

/// Keeps the weather at the place of the light up to date while the person wants it.
///
/// The last forecast is stored on the device, so the next launch shows it at once and
/// a while without a connection does not take it away.
@Observable
final class WeatherReport {

  typealias Source = (_ date: Date, _ place: GeographicCoordinate) async throws -> WeatherForecast

  /// Whether the person wants to see the weather. Off at first, because Apple then
  /// receives the approximate place.
  nonisolated static let storageKey = "showsWeather"

  /// The other sources of the weather, which Apple's terms ask to link to.
  nonisolated static let dataSources = URL(
    string: "https://developer.apple.com/weatherkit/data-source-attribution/")!

  /// How long a forecast is good before a newer one is asked for.
  static let lifetime: TimeInterval = 3_600
  static let retryDelay: TimeInterval = 5 * 60
  /// How long a forecast stands in when no newer one can be had. An older one would
  /// pass for the present although the weather has long turned.
  static let longestUse: TimeInterval = 12 * 3_600

  fileprivate struct Entry: Codable {
    let forecast: WeatherForecast
    let place: GeographicCoordinate
    let date: Date
  }

  private var entry: Entry?

  @ObservationIgnored
  private let file: URL
  @ObservationIgnored
  private let source: Source

  init(
    file: URL = .cachesDirectory.appending(path: "weather.json"),
    source: @escaping Source = WeatherForecast.fromAppleWeather
  ) {
    self.file = file
    self.source = source
    entry = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }
  }

  func forecast(for place: GeographicCoordinate, at date: Date) -> WeatherForecast? {
    guard let entry, entry.isUsable(for: place, at: date) else { return nil }
    return entry.forecast
  }

  /// Asks for the weather whenever it is due, until the task is cancelled.
  func follow(_ place: GeographicCoordinate, present: () -> Date) async {
    while !Task.isCancelled {
      let delay = await update(for: place, at: present())
      try? await Task.sleep(for: .seconds(delay))
    }
  }

  /// - Returns: The seconds until the next update is due.
  func update(for place: GeographicCoordinate, at date: Date) async -> TimeInterval {
    if let entry, entry.place == place {
      let age = date.timeIntervalSince(entry.date)
      if (0..<Self.lifetime).contains(age) { return Self.lifetime - age }
    }
    let forecast = try? await source(date, place)
    // The place changed, or the weather is no longer wanted.
    guard !Task.isCancelled else { return Self.retryDelay }
    guard let forecast else {
      if let entry, !entry.isUsable(for: place, at: date) { forget() }
      return Self.retryDelay
    }
    let entry = Entry(forecast: forecast, place: place, date: date)
    self.entry = entry
    try? JSONEncoder().encode(entry).write(to: file, options: .atomic)
    return Self.lifetime
  }

  /// Erases the weather together with the place it belongs to.
  func forget() {
    entry = nil
    try? FileManager.default.removeItem(at: file)
  }
}

extension WeatherReport.Entry {

  /// The place is rounded to a tenth of a degree and can change by a step or two while
  /// one is at home. The weather there still fits until the new one arrives.
  fileprivate func isUsable(for place: GeographicCoordinate, at date: Date) -> Bool {
    abs(date.timeIntervalSince(self.date)) < WeatherReport.longestUse
      && abs(place.latitude - self.place.latitude) < 0.5
      && abs(place.longitude - self.place.longitude) < 0.5
  }
}
