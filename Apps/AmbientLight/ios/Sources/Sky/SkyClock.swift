import Foundation
import Observation
import SwiftUI

/// The time the sky shows: the present, or as far from it as the person moved it.
///
/// A moved sky keeps running at the pace of the clock. It is not stored, so the
/// light always starts from the present.
///
/// Debug builds accept launch arguments to look at another moment or place:
///
///     -CalmLightSkyDate 2026-12-27T16:20:00+09:00   start at this moment
///     -CalmLightSkySpeed 600                        run 600 times faster
///     -CalmLightSkyLatitude 35.7 -CalmLightSkyLongitude 139.8
@Observable
final class SkyClock {

  /// The farthest the sky moves from the present, either way.
  nonisolated static let reach: TimeInterval = 24 * 3_600

  /// How far the sky is from the present, in seconds. Later is positive.
  var shift: TimeInterval = 0 {
    didSet { moveLight(from: oldValue) }
  }

  /// Where the changes of the light are measured for the next move.
  @ObservationIgnored
  var coordinate = GeographicCoordinate.estimated(for: .current)

  /// The way the light takes, and how far along it the light has come, trailing
  /// softly behind the hand. Neither exists before the first move.
  @ObservationIgnored
  private var path: SkyPath?
  @ObservationIgnored
  private var lightDistance = SpringFollower(value: 0)
  @ObservationIgnored
  private var lastMoveDate = Date.distantPast

  /// `shift` as it was when the sky last came to rest, for what is too costly
  /// to follow it all the way.
  private(set) var settledShift: TimeInterval = 0

  /// Whether the sky shows another minute than the present.
  var isShifted: Bool { abs(shift) >= 60 }

  @ObservationIgnored
  private let start = Date()

  func settle() {
    settledShift = shift
  }

  /// Seconds since the light appeared, for motion that has no real-world phase.
  ///
  /// The shader receives this as a 32-bit float, whose steps grow with its
  /// value and would make the motion stutter after a day or more. So the motion
  /// runs forward for four hours and then back again, which slow noise hides.
  func motionTime(at date: Date) -> TimeInterval {
    let turn: TimeInterval = 4 * 3_600
    let phase = date.timeIntervalSince(start).truncatingRemainder(dividingBy: 2 * turn)
    return phase <= turn ? phase : 2 * turn - phase
  }

  /// The time the sky shows at `date`.
  func skyDate(at date: Date = .now) -> Date {
    present(at: date).addingTimeInterval(shift)
  }

  /// The time the light shows at `date`, on its way to `skyDate(at:)`.
  func lightDate(at date: Date) -> Date {
    let lightShift = path?.shift(at: lightDistance.value(at: date)) ?? 0
    return present(at: date).addingTimeInterval(lightShift)
  }

  private func moveLight(from oldShift: TimeInterval) {
    let now = Date.now
    // The path is only replaced once the light has long come to rest, since
    // distances on two paths do not compare.
    let path: SkyPath
    if let currentPath = self.path, now.timeIntervalSince(lastMoveDate) < 5 {
      path = currentPath
    } else {
      path = SkyPath(present: present(at: now), coordinate: coordinate)
      self.path = path
      lightDistance = SpringFollower(value: path.distance(at: oldShift))
    }
    lastMoveDate = now
    lightDistance.follow(path.distance(at: shift), at: now)
  }

  /// The time the sky last came to rest on, carried on to now.
  func settledSkyDate() -> Date {
    present().addingTimeInterval(settledShift)
  }

  /// The current time, which debug builds can replace.
  func present(at date: Date = .now) -> Date {
    #if DEBUG
    let origin = Self.debugDate ?? start
    return origin.addingTimeInterval(date.timeIntervalSince(start) * Self.debugSpeed)
    #else
    return date
    #endif
  }

  #if DEBUG
  private static let debugDate = UserDefaults.standard.string(forKey: "CalmLightSkyDate")
    .flatMap { ISO8601DateFormatter().date(from: $0) }

  private static let debugSpeed = UserDefaults.standard.object(forKey: "CalmLightSkySpeed") == nil
    ? 1 : UserDefaults.standard.double(forKey: "CalmLightSkySpeed")

  static let debugCoordinate: GeographicCoordinate? = {
    let defaults = UserDefaults.standard
    guard defaults.object(forKey: "CalmLightSkyLatitude") != nil,
      defaults.object(forKey: "CalmLightSkyLongitude") != nil
    else { return nil }
    return GeographicCoordinate(
      latitude: defaults.double(forKey: "CalmLightSkyLatitude"),
      longitude: defaults.double(forKey: "CalmLightSkyLongitude")
    )
  }()
  #endif
}

/// A value on a spring toward a target that may move at any time.
///
/// Each new target takes over the position and the speed of the moment. SwiftUI
/// animations did not get anywhere while the ruler gave them a new target in
/// every frame, and jumped once it stopped.
///
/// SwiftUI reports the speed of a spring that is damped more than critically as
/// too high, by the whole way from its start to its target per second. The quick
/// spring of the ruler bears that, but a slow one would run past a target that
/// moves.
nonisolated struct SpringFollower {

  private var spring: Spring
  private(set) var target: Double
  private var startValue: Double
  private var startVelocity = 0.0
  private var startDate = Date.distantPast

  /// The ruler's spring sets off at once and eases out slowly, without passing
  /// the target.
  init(value: Double, spring: Spring = Spring(duration: 0.6, bounce: -0.4)) {
    self.spring = spring
    target = value
    startValue = value
  }

  func value(at date: Date) -> Double {
    startValue
      + spring.value(
        target: target - startValue,
        initialVelocity: startVelocity,
        time: elapsedTime(at: date)
      )
  }

  mutating func follow(_ target: Double, with spring: Spring? = nil, at date: Date) {
    let value = value(at: date)
    startVelocity = self.spring.velocity(
      target: self.target - startValue,
      initialVelocity: startVelocity,
      time: elapsedTime(at: date)
    )
    startValue = value
    startDate = date
    self.target = target
    self.spring = spring ?? self.spring
  }

  /// Lets the value come to rest within about a quarter of a second, without
  /// turning back.
  mutating func runOut(at date: Date) {
    let spring = Spring(duration: 0.5)
    follow(value(at: date), with: spring, at: date)
    // On its way to here, a spring that is damped critically only slows down.
    target += startVelocity * spring.duration / (2 * .pi)
  }

  private func elapsedTime(at date: Date) -> TimeInterval {
    // A frame can be dated just before the latest target. Later than a minute,
    // the spring rests, and its formula need not cope with huge times. It also
    // rests after the device's clock has been set back.
    let time = date.timeIntervalSince(startDate)
    return time < -1 ? 60 : min(max(time, 0), 60)
  }
}
