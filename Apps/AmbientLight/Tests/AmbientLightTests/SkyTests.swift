import CoreGraphics
import Foundation
import SwiftUI
import Testing
import simd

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

/// One moment as the design study computes it.
///
/// The values are the output of `ephemeris` and `compose` in the web study
/// "Calm Light 空の一日", version 1798388241-e905, whose colors were settled by
/// eye. They change only when the design does.
struct SkyReference: CustomTestStringConvertible, Sendable {
  let name: String
  let date: String
  let coordinate: GeographicCoordinate
  let sun: SkyEphemeris.Direction
  let moon: SkyEphemeris.Direction
  let illuminatedFraction: Double
  let moonPresence: Double
  let stops: [SIMD3<Double>]

  var testDescription: String { name }

  static let all = [
    SkyReference(
      name: "dawn", date: "2026-12-27T06:20:00+09:00",
      coordinate: .init(latitude: 35.7, longitude: 139.7),
      sun: .init(altitude: -6.196477, azimuth: 114.371589),
      moon: .init(altitude: 35.107537, azimuth: 265.808034),
      illuminatedFraction: 0.885704, moonPresence: 0.647275,
      stops: [
        SIMD3(0.179713, -0.00103, -0.053662),
        SIMD3(0.264468, -0.002999, -0.086576),
        SIMD3(0.361998, 0.000669, -0.095879),
        SIMD3(0.589896, 0.004758, -0.073932),
        SIMD3(0.812029, 0.009492, -0.027989),
      ]
    ),
    SkyReference(
      name: "noon", date: "2026-12-27T11:44:00+09:00",
      coordinate: .init(latitude: 35.7, longitude: 139.7),
      sun: .init(altitude: 30.970358, azimuth: 180.518863),
      moon: .init(altitude: -24.486233, azimuth: 312.86504),
      illuminatedFraction: 0.868135, moonPresence: 0,
      stops: [
        SIMD3(0.524854, 0.028389, -0.021285),
        SIMD3(0.745947, 0.03154, 0.018428),
        SIMD3(0.851061, 0.026662, 0.047515),
        SIMD3(0.920616, 0.011751, 0.054447),
        SIMD3(0.974613, 0.00147, 0.028675),
      ]
    ),
    SkyReference(
      name: "sunset", date: "2026-12-27T16:36:00+09:00",
      coordinate: .init(latitude: 35.7, longitude: 139.7),
      sun: .init(altitude: -1.070919, azimuth: 241.698593),
      moon: .init(altitude: -34.741573, azimuth: 30.816977),
      illuminatedFraction: 0.851483, moonPresence: 0,
      stops: [
        SIMD3(0.250536, 0.068056, -0.053496),
        SIMD3(0.394139, 0.124123, -0.018861),
        SIMD3(0.535786, 0.162832, 0.04583),
        SIMD3(0.655201, 0.153303, 0.093259),
        SIMD3(0.775389, 0.086414, 0.113499),
      ]
    ),
    SkyReference(
      name: "dusk", date: "2026-12-27T17:10:00+09:00",
      coordinate: .init(latitude: 35.7, longitude: 139.7),
      sun: .init(altitude: -7.27555, azimuth: 246.443454),
      moon: .init(altitude: -31.079977, azimuth: 39.104658),
      illuminatedFraction: 0.849496, moonPresence: 0,
      stops: [
        SIMD3(0.198085, 0.010442, -0.076979),
        SIMD3(0.27577, 0.028087, -0.115516),
        SIMD3(0.351131, 0.043212, -0.132237),
        SIMD3(0.422888, 0.062435, -0.11816),
        SIMD3(0.517318, 0.067559, -0.083386),
      ]
    ),
    SkyReference(
      name: "halfmoon", date: "2026-12-31T04:00:00+09:00",
      coordinate: .init(latitude: 35.7, longitude: 139.7),
      sun: .init(altitude: -33.788555, azimuth: 95.799517),
      moon: .init(altitude: 41.435192, azimuth: 148.635208),
      illuminatedFraction: 0.501731, moonPresence: 1,
      stops: [
        SIMD3(0.122254, -0.000435, -0.034479),
        SIMD3(0.174712, -0.003696, -0.06028),
        SIMD3(0.22423, -0.007882, -0.068353),
        SIMD3(0.395878, -0.014288, -0.087828),
        SIMD3(0.646551, -0.008797, -0.075188),
      ]
    ),
    SkyReference(
      name: "fullmoon", date: "2027-01-22T22:00:00+09:00",
      coordinate: .init(latitude: 35.7, longitude: 139.7),
      sun: .init(altitude: -60.501592, azimuth: 295.413643),
      moon: .init(altitude: 60.218556, azimuth: 112.064176),
      illuminatedFraction: 0.999792, moonPresence: 1,
      stops: [
        SIMD3(0.142067, -0.000435, -0.034479),
        SIMD3(0.203027, -0.003696, -0.06028),
        SIMD3(0.26057, -0.007882, -0.068353),
        SIMD3(0.460037, -0.014288, -0.087828),
        SIMD3(0.646551, -0.008797, -0.075188),
      ]
    ),
    SkyReference(
      name: "moonless", date: "2026-12-27T19:00:00+09:00",
      coordinate: .init(latitude: 35.7, longitude: 139.7),
      sun: .init(altitude: -28.636693, azimuth: 260.623435),
      moon: .init(altitude: -15.001796, azimuth: 60.769),
      illuminatedFraction: 0.843003, moonPresence: 0,
      stops: [
        SIMD3(0.124948, 0.000557, -0.031549),
        SIMD3(0.158943, 0.000972, -0.053448),
        SIMD3(0.180498, -0.000522, -0.068468),
        SIMD3(0.203449, -0.002671, -0.08042),
        SIMD3(0.257854, -0.00587, -0.097347),
      ]
    ),
    SkyReference(
      name: "sydney", date: "2026-12-27T19:30:00+11:00",
      coordinate: .init(latitude: -33.9, longitude: 151.2),
      sun: .init(altitude: 6.240497, azimuth: 246.02993),
      moon: .init(altitude: -41.262234, azimuth: 100.28603),
      illuminatedFraction: 0.848323, moonPresence: 0,
      stops: [
        SIMD3(0.317156, 0.090265, 0.003431),
        SIMD3(0.50084, 0.129272, 0.068153),
        SIMD3(0.663157, 0.127812, 0.117799),
        SIMD3(0.770894, 0.076855, 0.134805),
        SIMD3(0.879305, 0.024655, 0.102819),
      ]
    ),
    SkyReference(
      name: "moonrise", date: "2027-01-22T17:20:00+09:00",
      coordinate: .init(latitude: 35.7, longitude: 139.7),
      sun: .init(altitude: -5.050971, azimuth: 249.321876),
      moon: .init(altitude: 6.838462, azimuth: 68.523248),
      illuminatedFraction: 0.999359, moonPresence: 0.404308,
      stops: [
        SIMD3(0.199614, 0.020752, -0.06563),
        SIMD3(0.296188, 0.051291, -0.089084),
        SIMD3(0.403908, 0.088401, -0.069073),
        SIMD3(0.596183, 0.111519, 0.000199),
        SIMD3(0.769396, 0.071759, 0.044057),
      ]
    ),
  ]
}

struct SkyReferenceTests {

  @Test(arguments: SkyReference.all)
  func matchesTheDesignStudy(reference: SkyReference) throws {
    let sky = try sky(reference.date, reference.coordinate)
    #expect(abs(sky.sun.altitude - reference.sun.altitude) < 0.0001)
    #expect(abs(sky.sun.azimuth - reference.sun.azimuth) < 0.0001)
    #expect(abs(sky.moon.altitude - reference.moon.altitude) < 0.0001)
    #expect(abs(sky.moon.azimuth - reference.moon.azimuth) < 0.0001)
    #expect(abs(sky.moonAppearance.illuminatedFraction - reference.illuminatedFraction) < 0.00001)

    let composition = SkyComposition(sky: sky, coordinate: reference.coordinate, size: phone)
    #expect(abs(Double(composition.moonPresence) - reference.moonPresence) < 0.0001)
    #expect(composition.palette.stops.count == reference.stops.count)
    for (stop, expected) in zip(composition.palette.stops, reference.stops) {
      #expect(simd_reduce_max(simd_abs(stop - expected)) < 0.00001)
    }
  }
}

struct SkyCompositionTests {

  private func composition(
    _ date: String, _ place: GeographicCoordinate = tokyo, size: CGSize = phone
  ) throws -> SkyComposition {
    SkyComposition(sky: try sky(date, place), coordinate: place, size: size)
  }

  @Test func sunlightCrossesTowardTheWestAsSeenInEachHemisphere() throws {
    let tokyoMorning = try composition("2026-12-26T23:00:00Z")
    let tokyoAfternoon = try composition("2026-12-27T06:00:00Z")
    #expect(tokyoMorning.sunDirection.x < 0)
    #expect(tokyoAfternoon.sunDirection.x > 0)

    let sydneyMorning = try composition("2026-12-26T20:00:00Z", sydney)
    let sydneyAfternoon = try composition("2026-12-27T07:00:00Z", sydney)
    #expect(sydneyMorning.sunDirection.x > 0)
    #expect(sydneyAfternoon.sunDirection.x < 0)
  }

  @Test func sunlightComesFromAboveAtNoonAndFromBelowAtNight() throws {
    let noon = try composition("2026-12-27T03:00:00Z")
    let night = try composition("2026-12-27T10:00:00Z")
    #expect(noon.sunDirection.y > 0.99)
    #expect(night.sunDirection.y < 0)
    #expect(noon.sunFill > night.sunFill)
  }

  @Test func widerDisplaysLetTheLightLeanFurther() throws {
    let evening = "2026-12-27T07:00:00Z"
    let portrait = try composition(evening)
    let landscape = try composition(evening, size: CGSize(width: 852, height: 393))
    #expect(landscape.sunDirection.x > portrait.sunDirection.x)
  }

  @Test func moonShinesOnlyInADarkSkyAboveTheHorizon() throws {
    #expect(try composition("2026-12-26T14:00:00Z").moonPresence == 1)
    #expect(try composition("2026-12-27T03:00:00Z").moonPresence == 0)
    // Dark, but before the 20:21 JST moonrise.
    #expect(try composition("2026-12-27T10:00:00Z").moonPresence == 0)
  }

  @Test func onlyTheFullMoonLosesItsShadow() throws {
    let full = try composition("2027-01-22T13:00:00Z")
    #expect(full.moonFullness == 1)
    let half = try composition("2026-12-30T19:00:00Z")
    #expect(half.moonFullness == 0)
    #expect(abs(half.moonFill - 0.5) < 0.01)
  }
}

struct SkyPatternTests {

  /// Midnight in London is Greenwich's in winter, and comes an hour before it in
  /// summer.
  @Test(arguments: ["Asia/Tokyo", "Europe/Berlin", "Europe/London", "America/Santiago"])
  func everyDateHasItsOwnPattern(zone: String) throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: zone))
    let noon = try #require(
      calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12))
    )
    let patterns = try (0..<3 * 365).map { offset in
      let date = try #require(calendar.date(byAdding: .day, value: offset, to: noon))
      return SkyPattern(date: date, timeZone: calendar.timeZone)
    }
    let neighbors = zip(patterns, patterns.dropFirst())
    #expect(neighbors.allSatisfy { $1.day == $0.day + 1 })
    // The largest of the three waves makes most of the difference to be seen.
    #expect(neighbors.allSatisfy { abs($1.bends.x - $0.bends.x) > 0.5 })
  }

  /// The clocks change on the two days in Berlin, which take 23 and 25 hours.
  /// The one in Santiago starts at one o'clock.
  @Test(arguments: [
    ("Asia/Tokyo", "2026-12-29T15:00:00Z"),
    ("Europe/Berlin", "2026-03-28T23:00:00Z"),
    ("Europe/Berlin", "2026-03-29T22:00:00Z"),
    ("Europe/Berlin", "2026-10-24T22:00:00Z"),
    ("Europe/Berlin", "2026-10-25T23:00:00Z"),
    ("America/Santiago", "2026-09-06T04:00:00Z"),
  ])
  func changesOnlyWhileTheLightRestsAtMidnight(zone: String, midnight: String) throws {
    let timeZone = try #require(TimeZone(identifier: zone))
    let midnight = try Date(midnight, strategy: .iso8601)
    func pattern(after seconds: TimeInterval) -> SkyPattern {
      SkyPattern(date: midnight.addingTimeInterval(seconds), timeZone: timeZone)
    }
    #expect(pattern(after: -1).day + 1 == pattern(after: 0).day)
    #expect(pattern(after: 0).day == pattern(after: 22 * 3_600).day)
    #expect(pattern(after: -1).strength < 0.001)
    #expect(pattern(after: 0).strength == 0)
    #expect(pattern(after: -120).strength == 1)
    #expect(pattern(after: 120).strength == 1)
  }
}

struct SkyLightFrameTests {

  private let noInsets = EdgeInsets()

  @Test func fullScreenIgnoresTheSafeArea() {
    let insets = EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0)
    #expect(SkyLightFrame.fullScreen.lightSize(in: phone, safeAreaInsets: insets) == phone)
  }

  @Test func capsuleStaysCenteredBesideACameraCutout() {
    let size = SkyLightFrame.capsule.lightSize(
      in: CGSize(width: 874, height: 402),
      safeAreaInsets: EdgeInsets(top: 0, leading: 62, bottom: 20, trailing: 0)
    )
    #expect(size == CGSize(width: 750, height: 362))
  }

  @Test func capsuleStandsUnlessTheDisplayIsWide() {
    let portrait = SkyLightFrame.capsule.lightSize(
      in: CGSize(width: 834, height: 1_210), safeAreaInsets: noInsets)
    let landscape = SkyLightFrame.capsule.lightSize(
      in: CGSize(width: 1_210, height: 834), safeAreaInsets: noInsets)
    let wide = SkyLightFrame.capsule.lightSize(
      in: CGSize(width: 1_600, height: 834), safeAreaInsets: noInsets)
    #expect(portrait.height > portrait.width)
    #expect(landscape.height > landscape.width)
    #expect(wide.width > wide.height)
  }
}

struct LightExposureTests {

  @Test func hdrNeverBrightensTheNight() {
    #expect(LightExposure.exposure(availableHeadroom: 8, daylight: 0) == 1)
  }

  @Test func daylightUsesOnlyTheHeadroomTheDisplayHas() {
    #expect(LightExposure.exposure(availableHeadroom: 8, daylight: 1) > 1)
    #expect(LightExposure.exposure(availableHeadroom: 1.5, daylight: 1) == 1.5)
    #expect(LightExposure.exposure(availableHeadroom: 1, daylight: 1) == 1)
  }
}

@MainActor struct SkyClockTests {

  @Test func motionStaysContinuousAndSmall() {
    let clock = SkyClock()
    let start = Date.now
    var previous = clock.motionTime(at: start)
    for minute in 1...(3 * 24 * 60) {
      let time = clock.motionTime(at: start.addingTimeInterval(Double(minute) * 60))
      #expect(abs(time - previous) <= 60.001)
      #expect((0...14_400).contains(time))
      previous = time
    }
  }

  @Test func movedSkyKeepsRunning() {
    let clock = SkyClock()
    let start = Date.now
    clock.shift = 3 * 3_600
    let hourLater = start.addingTimeInterval(3_600)
    #expect(abs(clock.skyDate(at: start).timeIntervalSince(clock.present(at: start)) - 10_800) < 0.001)
    #expect(abs(clock.skyDate(at: hourLater).timeIntervalSince(clock.skyDate(at: start)) - 3_600) < 0.001)
  }
}

struct SpringFollowerTests {

  /// The ruler gives a new target in every frame while it moves.
  @Test func followsAMovingTargetWithoutStallingOrJumping() {
    var follower = SpringFollower(value: 0)
    let start = Date.now
    let speed = 10_000.0
    var previous = 0.0
    var largestStep = 0.0

    for frame in 1...360 {
      let time = Double(frame) / 120
      let date = start.addingTimeInterval(time)
      if time <= 1 { follower.follow(speed * time, at: date) }
      let value = follower.value(at: date)
      #expect(value >= previous - 0.001)
      largestStep = max(largestStep, value - previous)
      previous = value
      if frame == 60 {
        #expect(value > 500 && value < speed * time)
      }
    }
    // Never faster than the hand, and there in the end.
    #expect(largestStep <= speed / 120 * 1.01)
    #expect(abs(previous - speed) < speed * 0.01)
  }

  @Test func restsAtTheTargetForLong() {
    var follower = SpringFollower(value: 0)
    let start = Date.now
    #expect(follower.value(at: start) == 0)
    follower.follow(3_600, at: start)
    #expect(abs(follower.value(at: start.addingTimeInterval(86_400)) - 3_600) < 0.01)
  }
}

struct SkyPathTests {

  private let tokyo = GeographicCoordinate(latitude: 35.7, longitude: 139.8)

  @Test func everyDistanceStandsForOneTime() throws {
    let path = SkyPath(
      present: try Date("2026-12-28T05:20:00Z", strategy: .iso8601), coordinate: tokyo)
    var previous = -1.0
    for shift in stride(from: -SkyClock.reach, through: SkyClock.reach, by: 420) {
      let distance = path.distance(at: shift)
      #expect(distance > previous)
      #expect(abs(path.shift(at: distance) - shift) < 0.01)
      previous = distance
    }
  }

  @Test func sunsetTakesMoreOfTheWayThanTheNight() throws {
    // 14:20 in Tokyo, where the sun sets at about 16:33.
    let path = SkyPath(
      present: try Date("2026-12-28T05:20:00Z", strategy: .iso8601), coordinate: tokyo)
    let hour = 3_600.0
    let sunset = path.distance(at: 3 * hour) - path.distance(at: 2 * hour)
    let night = path.distance(at: 12 * hour) - path.distance(at: 11 * hour)
    #expect(sunset > 5 * night)
  }
}

@MainActor struct LightFollowingTests {

  @Test func lightTrailsAndThenShowsTheChosenTime() {
    let clock = SkyClock()
    clock.shift = 5 * 3_600
    let now = Date.now
    #expect(clock.lightDate(at: now) < clock.skyDate(at: now).addingTimeInterval(-600))
    let later = now.addingTimeInterval(10)
    #expect(abs(clock.lightDate(at: later).timeIntervalSince(clock.skyDate(at: later))) < 1)
  }
}

struct RulerScaleTests {

  @Test(arguments: [-86_400.0, -900, 0, 5_400, 86_400])
  func offsetAndShiftMatch(shift: TimeInterval) {
    #expect(abs(RulerScale.shift(at: RulerScale.offset(for: shift)) - shift) < 0.001)
  }

  @Test func overscrollStaysWithinReach() {
    #expect(RulerScale.shift(at: -200) == -SkyClock.reach)
    #expect(RulerScale.shift(at: RulerScale.length + 200) == SkyClock.reach)
  }
}

struct ObserverLocationTests {

  @Test func estimateIgnoresDaylightSavingTime() throws {
    let newYork = try #require(TimeZone(identifier: "America/New_York"))
    let july = try Date("2026-07-01T00:00:00Z", strategy: .iso8601)
    #expect(GeographicCoordinate.estimated(for: newYork, at: july).longitude == -75)
  }

  @Test @MainActor func onlyAStoredPlaceCountsAsKnown() throws {
    let name = "ObserverLocationTests"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }

    #expect(ObserverLocation(defaults: defaults).isEstimated)

    defaults.set(35.7, forKey: "observerLatitude")
    defaults.set(139.8, forKey: "observerLongitude")
    #expect(!ObserverLocation(defaults: defaults).isEstimated)
  }
}
