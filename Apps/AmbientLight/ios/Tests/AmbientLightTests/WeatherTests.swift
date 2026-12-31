import Foundation
import SwiftUI
import Testing

@testable import AmbientLight

private let tokyo = GeographicCoordinate(latitude: 35.68, longitude: 139.77)
private let midnight = Date(timeIntervalSince1970: 1_798_297_200)  // 2026-12-27 00:00 in Tokyo

private func forecast(
  hours: Int = 72,
  temperature: (Int) -> Double = { _ in 10 },
  precipitation: (Int) -> WeatherForecast.Precipitation? = { _ in nil }
) -> WeatherForecast {
  WeatherForecast(
    hours: (0..<hours).map {
      WeatherForecast.Hour(
        date: midnight.addingTimeInterval(Double($0) * 3_600),
        temperature: temperature($0),
        condition: "Hour \($0)",
        precipitation: precipitation($0)
      )
    }
  )
}

private func day(_ forecast: WeatherForecast, startingAfter hours: Double = 0) -> WeatherDay? {
  WeatherDay(
    forecast: forecast,
    start: midnight.addingTimeInterval(hours * 3_600),
    coordinate: tokyo
  )
}

struct WeatherDayTests {

  @Test func startsBetweenTwoHours() throws {
    let day = try #require(day(forecast(temperature: Double.init), startingAfter: 5.25))
    #expect(day.condition == "Hour 5")
    #expect(day.temperatures.count == 25)
    #expect(abs(day.temperatures[0] - 5.25) < 1e-9)
    #expect(abs(day.temperatures[24] - 29.25) < 1e-9)
  }

  @Test func rainKeepsItsOwnHours() throws {
    let day = try #require(
      day(
        forecast(precipitation: { [10, 12].contains($0) ? .init(kind: .rain, amount: 1) : nil }),
        startingAfter: 10 + 2.0 / 3))
    #expect(day.precipitation.indices.filter { day.precipitation[$0] != nil } == [0, 2])
    #expect(day.precipitationHour(at: 0) == 0)
    #expect(abs(day.precipitationHour(at: 2) - 4.0 / 3) < 1e-9)
    #expect(day.precipitationDate(at: 2) == midnight.addingTimeInterval(12 * 3_600))
  }

  @Test func disappearsWithoutAWholeDayOfData() {
    #expect(day(forecast(), startingAfter: -0.1) == nil)
    #expect(day(forecast(), startingAfter: 46.5) != nil)
    #expect(day(forecast(), startingAfter: 47) == nil)
    #expect(day(forecast(hours: 0)) == nil)
  }

  @Test func findsSunriseAndSunset() throws {
    // Tokyo on this day, by the National Astronomical Observatory: 6:49 and 16:33.
    let crossings = try #require(day(forecast())).horizonCrossings
    try #require(crossings.count == 2)
    #expect(abs(crossings[0] - (6 + 49.0 / 60)) < 0.04)
    #expect(abs(crossings[1] - (16 + 33.0 / 60)) < 0.04)
  }

  @Test func hasNoSunriseInPolarNight() throws {
    let day = try #require(
      WeatherDay(
        forecast: forecast(), start: midnight,
        coordinate: GeographicCoordinate(latitude: 78, longitude: 15)))
    #expect(day.horizonCrossings.isEmpty)
  }

  @Test func labelsHighAndLowOnlyWhereThereIsRoom() throws {
    func labels(peak: Int, wet: Range<Int> = 0..<0) throws -> (high: Int?, low: Int?) {
      let forecast = forecast(
        temperature: { cos(2 * .pi * Double($0 - peak) / 24) * 5 },
        precipitation: { wet.contains($0) ? .init(kind: .rain, amount: 2) : nil }
      )
      return try #require(day(forecast)).labeledHours
    }
    #expect(try labels(peak: 6) == (6, 18))
    #expect(try labels(peak: 1) == (nil, 13))
    // Rain hangs where the label of the low would stand.
    #expect(try labels(peak: 6, wet: 17..<20) == (6, nil))
    #expect(try #require(day(forecast())).labeledHours == (nil, nil))
  }
}

struct WeatherCurveTests {

  @Test func spansTheWholeHeightAndWidth() throws {
    let day = try #require(day(forecast(temperature: { $0 == 12 ? 40 : 0 })))
    let curve = WeatherCurve(day: day, width: 248, top: 24)
    #expect(curve.point(at: 0) == CGPoint(x: 4, y: 24 + WeatherCurve.rise))
    #expect(abs(curve.point(at: 12).x - 124) < 1e-9)
    #expect(abs(curve.point(at: 12).y - 24) < 1e-9)
    #expect(curve.point(at: 24).x == 244)
  }

  @Test func leavesOutSmallUpsAndDowns() throws {
    // A warm afternoon, from which every other hour strays by 0.6 degrees.
    func afternoon(_ hour: Int) -> Double { 10 - 5 * cos(2 * .pi * Double(hour - 2) / 24) }
    let day = try #require(
      day(forecast(temperature: { afternoon($0) + ($0.isMultiple(of: 2) ? 0.3 : -0.3) })))
    let line = day.smoothedTemperatures
    let turns = (1..<line.count - 1).filter {
      (line[$0] - line[$0 - 1]) * (line[$0 + 1] - line[$0]) < 0
    }
    #expect(turns.count == 2)
    for hour in line.indices {
      #expect(abs(line[hour] - afternoon(hour)) < 0.7)
    }
    #expect(abs(line[0] - day.temperatures[0]) < 1e-9)
  }

  @Test func drawnPathMeetsTheMarksOnIt() throws {
    let day = try #require(day(forecast(temperature: { sin(Double($0) / 3) * 9 })))
    let curve = WeatherCurve(day: day, width: 300, top: 24)
    // As wide as it is drawn, since an outline is only an approximation.
    let outline = curve.path.strokedPath(StrokeStyle(lineWidth: 1.5))
    for hour in stride(from: 0.3, to: 24, by: 0.7) {
      #expect(outline.contains(curve.point(at: hour)))
    }
  }

  @Test func keepsAFlatDayFlat() throws {
    let day = try #require(day(forecast(temperature: { $0.isMultiple(of: 2) ? 7 : 8 })))
    let curve = WeatherCurve(day: day, width: 300, top: 24)
    let height = abs(curve.point(at: 0).y - curve.point(at: 1).y)
    #expect(height < WeatherCurve.rise / 7)
  }
}

@MainActor
struct WeatherReportTests {

  private struct NoConnection: Error {}

  /// Stands in for Apple Weather.
  private final class Service {
    var requests = 0
    var isReachable = true

    func forecast() throws -> WeatherForecast {
      requests += 1
      guard isReachable else { throw NoConnection() }
      return AmbientLightTests.forecast(temperature: { _ in Double(self.requests) })
    }
  }

  private let file = URL.temporaryDirectory.appending(path: "WeatherReportTests-\(UUID()).json")
  private let service = Service()

  private func report() -> WeatherReport {
    WeatherReport(file: file) { [service] _, _ in try service.forecast() }
  }

  private func time(_ hours: Double) -> Date { midnight.addingTimeInterval(hours * 3_600) }

  @Test func asksAgainOnlyAfterAnHourOrForAnotherPlace() async {
    let report = report()
    #expect(await report.update(for: tokyo, at: time(0)) == 3_600)
    #expect(await report.update(for: tokyo, at: time(0.75)) == 900)
    #expect(service.requests == 1)

    _ = await report.update(for: tokyo, at: time(1))
    #expect(service.requests == 2)
    #expect(report.forecast(for: tokyo, at: time(1))?.hours[0].temperature == 2)

    let osaka = GeographicCoordinate(latitude: 34.7, longitude: 135.5)
    #expect(report.forecast(for: osaka, at: time(1)) == nil)
    _ = await report.update(for: osaka, at: time(1))
    #expect(service.requests == 3)
    #expect(report.forecast(for: osaka, at: time(1)) != nil)
  }

  @Test func remembersTheWeatherUntilItIsForgotten() async {
    let first = report()
    _ = await first.update(for: tokyo, at: time(0))
    let expected = first.forecast(for: tokyo, at: time(0))
    #expect(expected != nil)

    let second = report()
    #expect(second.forecast(for: tokyo, at: time(0.5)) == expected)
    second.forget()
    #expect(second.forecast(for: tokyo, at: time(0.5)) == nil)
    #expect(report().forecast(for: tokyo, at: time(0.5)) == nil)
  }

  @Test func withoutAConnectionKeepsTheWeatherForHalfADay() async {
    let report = report()
    _ = await report.update(for: tokyo, at: time(0))
    service.isReachable = false
    #expect(await report.update(for: tokyo, at: time(2)) == WeatherReport.retryDelay)
    #expect(report.forecast(for: tokyo, at: time(11.9)) != nil)
    #expect(report.forecast(for: tokyo, at: time(12)) == nil)
  }

  @Test func dropsAnAnswerThatIsNoLongerWanted() async {
    let service = service
    let report = WeatherReport(file: file) { _, _ in
      try? await Task.sleep(for: .seconds(60))
      return try service.forecast()
    }
    let task = Task { await report.follow(tokyo) { midnight } }
    await Task.yield()
    task.cancel()
    await task.value
    #expect(report.forecast(for: tokyo, at: midnight) == nil)
    #expect(!FileManager.default.fileExists(atPath: file.path()))
  }
}
