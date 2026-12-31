import CoreLocation
import Foundation
import WeatherKit

extension WeatherForecast {

  /// Asks Apple Weather for the hours around `date`.
  ///
  /// The days ahead are there so that the time ruler and a while without a
  /// connection both still find a full 24 hours.
  static func fromAppleWeather(
    around date: Date, coordinate: GeographicCoordinate
  ) async throws -> WeatherForecast {
    let hourly = try await WeatherService.shared.weather(
      for: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude),
      including: .hourly(
        startDate: date.addingTimeInterval(-3_600), endDate: date.addingTimeInterval(72 * 3_600))
    )
    return WeatherForecast(hours: hourly.map(Hour.init))
  }
}

extension WeatherForecast.Hour {
  fileprivate init(_ hour: HourWeather) {
    self.init(
      date: hour.date,
      temperature: hour.temperature.converted(to: .celsius).value,
      condition: hour.condition.description,
      precipitation: WeatherForecast.Precipitation(hour)
    )
  }
}

extension WeatherForecast.Precipitation {
  /// In millimeters an hour. Apple Weather gives a few thousandths of a millimeter
  /// to many hours that it calls merely cloudy. Drawn, they would make a dry day
  /// look wet.
  private static let smallestAmount = 0.1

  fileprivate init?(_ hour: HourWeather) {
    let amount = hour.precipitationAmount.converted(to: .millimeters).value
    guard amount >= Self.smallestAmount else { return nil }
    let kind: Kind? =
      switch hour.precipitation {
      case .none: nil
      case .snow: .snow
      case .rain, .hail, .mixed, .sleet: .rain
      @unknown default: .rain
      }
    guard let kind else { return nil }
    self.init(kind: kind, amount: amount)
  }
}
