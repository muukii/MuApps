import Foundation

/// The weather to come at one place, hour by hour.
///
/// It knows nothing of the service that made it, so the drawing can be tried out
/// and tested without one.
nonisolated struct WeatherForecast: Equatable, Codable, Sendable {

  struct Hour: Equatable, Codable, Sendable {
    /// The start of the hour.
    let date: Date
    /// In degrees Celsius.
    let temperature: Double
    /// What the sky is like, in words such as "Mostly Cloudy".
    let condition: String
    let precipitation: Precipitation?
  }

  struct Precipitation: Equatable, Codable, Sendable {
    enum Kind: String, Codable, Sendable {
      case rain
      case snow
    }
    let kind: Kind
    /// Millimeters of water in the hour.
    let amount: Double
  }

  /// One after another without a gap, earliest first.
  let hours: [Hour]
}

/// The 24 hours after `start`, sampled once an hour from there.
nonisolated struct WeatherDay: Equatable, Sendable {

  static let hourCount = 24

  let start: Date
  let condition: String
  /// In degrees Celsius, at `start` and after each of the 24 hours.
  let temperatures: [Double]
  /// What falls in each hour of the forecast, from the one that `start` lies in.
  let precipitation: [WeatherForecast.Precipitation?]
  /// When the first of these hours began.
  private let firstHour: Date
  /// When the sun rises or sets, in hours after `start`.
  let horizonCrossings: [Double]

  var low: Double { temperatures.min()! }
  var high: Double { temperatures.max()! }

  /// - Returns: `nil` unless `forecast` covers all of the 24 hours. Old data
  ///   therefore disappears instead of passing for the present.
  init?(forecast: WeatherForecast, start: Date, coordinate: GeographicCoordinate) {
    let hours = forecast.hours
    guard let first = hours.first else { return nil }
    let offset = start.timeIntervalSince(first.date) / 3_600
    guard offset >= 0, Int(offset) + Self.hourCount + 1 < hours.count else { return nil }

    let index = Int(offset)
    let share = offset - Double(index)
    self.start = start
    firstHour = hours[index].date
    condition = hours[index].condition
    temperatures = (index...index + Self.hourCount).map {
      hours[$0].temperature * (1 - share) + hours[$0 + 1].temperature * share
    }
    precipitation = hours[index...index + Self.hourCount].map(\.precipitation)
    horizonCrossings = Self.horizonCrossings(from: start, coordinate: coordinate)
  }

  /// When the hour of `precipitation[index]` begins.
  func precipitationDate(at index: Int) -> Date {
    firstHour.addingTimeInterval(Double(index) * 3_600)
  }

  /// The same in hours after `start`. What is already falling begins with the line.
  func precipitationHour(at index: Int) -> Double {
    max(0, precipitationDate(at: index).timeIntervalSince(start) / 3_600)
  }

  private static func horizonCrossings(
    from start: Date, coordinate: GeographicCoordinate
  ) -> [Double] {
    // The sun moves so evenly within a quarter of an hour that a straight line
    // finds the horizon to the minute.
    let step = 0.25
    let heights = stride(from: 0, through: Double(hourCount), by: step).map { hour in
      SkyEphemeris(date: start.addingTimeInterval(hour * 3_600), coordinate: coordinate)
        .sun.altitude + 0.833
    }
    return heights.indices.dropLast().compactMap { index in
      let (before, after) = (heights[index], heights[index + 1])
      guard (before < 0) != (after < 0) else { return nil }
      return (Double(index) + before / (before - after)) * step
    }
  }
}

#if DEBUG
/// Made-up weather to try the drawing with, chosen by a launch argument:
///
///     -CalmLightWeather rain        or clear, cloudy, snow, flat
///
/// It exists only in debug builds, so it can never pass for the real weather.
nonisolated enum SampleWeather: String, CaseIterable {
  case clear
  case cloudy
  case rain
  case snow
  case flat

  static let launchChoice = UserDefaults.standard.string(forKey: "CalmLightWeather")
    .flatMap(SampleWeather.init(rawValue:))

  /// Three days from the last full hour before `date`.
  func forecast(from date: Date, calendar: Calendar = .current) -> WeatherForecast {
    let start = calendar.dateInterval(of: .hour, for: date)!.start
    return WeatherForecast(
      hours: (0..<72).map { index in
        let date = start.addingTimeInterval(Double(index) * 3_600)
        let warmth = pow(
          0.5 + 0.5 * cos(2 * .pi * Double(calendar.component(.hour, from: date) - 14) / 24), 1.2)
        let amount = wetHours.contains(index)
          ? 6 * sin(.pi * (Double(index - wetHours.lowerBound) + 0.7) / Double(wetHours.count + 1))
          : 0
        return WeatherForecast.Hour(
          date: date,
          temperature: temperatures.lowerBound
            + (temperatures.upperBound - temperatures.lowerBound) * warmth,
          condition: condition,
          precipitation: amount > 0 ? .init(kind: kind, amount: amount) : nil
        )
      }
    )
  }

  private var condition: String {
    switch self {
    case .clear: "Clear"
    case .cloudy: "Mostly Cloudy"
    case .rain: "Rain"
    case .snow: "Snow"
    case .flat: "Foggy"
    }
  }

  private var temperatures: ClosedRange<Double> {
    switch self {
    case .clear: 1...11
    case .cloudy: 4...11
    case .rain: 3...10
    case .snow: -6 ... -1
    case .flat: 7...8
    }
  }

  private var wetHours: Range<Int> {
    switch self {
    case .clear, .flat: 0..<0
    case .cloudy: 7..<15
    case .rain: 0..<6
    case .snow: 0..<10
    }
  }

  private var kind: WeatherForecast.Precipitation.Kind {
    switch self {
    case .snow: .snow
    case .clear, .cloudy, .rain, .flat: .rain
    }
  }
}
#endif
