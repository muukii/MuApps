import CoreGraphics
import Foundation
import Testing

@testable import AmbientLight

private let tokyo = GeographicCoordinate(latitude: 35.68, longitude: 139.77)
private let sydney = GeographicCoordinate(latitude: -33.87, longitude: 151.21)
private let phone = CGSize(width: 393, height: 852)

private func sky(_ date: String, _ coordinate: GeographicCoordinate) throws -> SkyEphemeris {
  SkyEphemeris(date: try Date(date, strategy: .iso8601), coordinate: coordinate)
}

/// Reference values come from the US Naval Observatory's celestial navigation
/// service (aa.usno.navy.mil/api/celnav), and Meeus, *Astronomical Algorithms*.
struct SkyEphemerisTests {

  @Test(arguments: [
    ("2026-12-27T03:00:00Z", tokyo, 30.833, 184.876),
    ("2026-12-27T07:20:00Z", tokyo, 1.712, 239.399),
    ("2026-06-21T22:00:00Z", tokyo, 28.569, 80.413),
    ("2026-12-27T03:00:00Z", sydney, 72.477, 302.802),
  ])
  func sunMatchesAlmanac(
    date: String, place: GeographicCoordinate, altitude: Double, azimuth: Double
  ) throws {
    let sun = try sky(date, place).sun
    #expect(abs(sun.altitude - altitude) < 0.05)
    #expect(abs(sun.azimuth - azimuth) < 0.05)
  }

  @Test func moonMatchesAlmanac() throws {
    let sky = try sky("2026-12-26T14:00:00Z", tokyo)
    // The service lists 44.230° for the Earth's centre and 0.732° of parallax.
    #expect(abs(sky.moon.altitude - 43.497) < 0.5)
    #expect(abs(sky.moon.azimuth - 98.750) < 0.5)
    #expect(abs(sky.moonAppearance.illuminatedFraction - 0.91) < 0.01)
  }

  @Test func moonDiscMatchesMeeusExample48a() throws {
    let moon = try sky("1992-04-12T00:00:00Z", .init(latitude: 0, longitude: 0)).moonAppearance
    #expect(abs(moon.illuminatedFraction - 0.6786) < 0.005)
    let fromNorth = (moon.brightLimbAngle - moon.northAngle + 360)
      .truncatingRemainder(dividingBy: 360)
    #expect(abs(fromNorth - 285.0) < 0.5)
  }
}

struct SkyCompositionTests {

  private func composition(
    _ date: String, _ place: GeographicCoordinate = tokyo
  ) throws -> SkyComposition {
    SkyComposition(sky: try sky(date, place), coordinate: place, size: phone)
  }

  @Test func sunDisappearsBelowTheHorizonAtSunset() throws {
    // The almanac gives 16:34 JST for sunset on this day.
    let atSunset = try composition("2026-12-27T07:34:00Z")
    let upperEdge = atSunset.sun.center.y - atSunset.radius
    #expect(abs(upperEdge - atSunset.horizon) < 10)

    let hourBefore = try composition("2026-12-27T06:34:00Z")
    #expect(hourBefore.sun.center.y + hourBefore.radius < hourBefore.horizon)
  }

  @Test func sunCrossesTowardTheWestAsSeenInEachHemisphere() throws {
    let tokyoMorning = try composition("2026-12-26T23:00:00Z")
    let tokyoAfternoon = try composition("2026-12-27T06:00:00Z")
    #expect(tokyoMorning.sun.center.x < tokyoAfternoon.sun.center.x)

    let sydneyMorning = try composition("2026-12-26T20:00:00Z", sydney)
    let sydneyAfternoon = try composition("2026-12-27T07:00:00Z", sydney)
    #expect(sydneyMorning.sun.center.x > sydneyAfternoon.sun.center.x)
  }

  @Test func moonShinesOnlyInADarkSkyAboveTheHorizon() throws {
    #expect(try composition("2026-12-26T14:00:00Z").moon.intensity > 0)
    #expect(try composition("2026-12-27T03:00:00Z").moon.intensity == 0)
    // Dark, but before the 20:21 JST moonrise: only the night glow remains.
    let moonless = try composition("2026-12-27T10:00:00Z")
    #expect(moonless.moon.intensity == 0)
    #expect(moonless.nightGlow == 1)
  }

  @Test func lowSunIsRed() {
    let high = SkyComposition.sunlight(altitude: 60)
    let low = SkyComposition.sunlight(altitude: 0)
    #expect(high.y > 0.8)
    #expect(low.x == 1)
    #expect(low.y < 0.3)
    #expect(low.z < 0.01)
  }
}

struct ObserverLocationTests {

  @Test func estimateIgnoresDaylightSavingTime() throws {
    let newYork = try #require(TimeZone(identifier: "America/New_York"))
    let july = try Date("2026-07-01T00:00:00Z", strategy: .iso8601)
    #expect(ObserverLocation.estimatedCoordinate(for: newYork, at: july).longitude == -75)
  }
}
