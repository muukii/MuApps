import Foundation
import Observation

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
  var shift: TimeInterval = 0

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
