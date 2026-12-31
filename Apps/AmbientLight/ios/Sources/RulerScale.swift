import Foundation

/// How the ruler's length stands for time. Later is further along.
nonisolated enum RulerScale {

  /// An Apple TV is seen from across the room, on a ruler as wide as its display.
  /// There "10 AM" has to fit between the quarters beside it.
  #if os(tvOS)
  static let pointsPerHour: CGFloat = 200
  #else
  static let pointsPerHour: CGFloat = 48
  #endif

  /// The scrollable length, from the earliest to the latest shift.
  static let length = CGFloat(2 * SkyClock.reach / 3_600) * pointsPerHour

  static func offset(for shift: TimeInterval) -> CGFloat {
    CGFloat((shift + SkyClock.reach) / 3_600) * pointsPerHour
  }

  static func shift(at offset: CGFloat) -> TimeInterval {
    let shift = TimeInterval(offset / pointsPerHour) * 3_600 - SkyClock.reach
    return min(max(shift, -SkyClock.reach), SkyClock.reach)
  }

  /// The shift one step away from `shift`, for the arrows of a remote.
  ///
  /// Steps go to the quarters of an hour on the clock. The present lies between two
  /// of them and is a step of its own, so that it is not passed over.
  static func step(_ direction: StepDirection, from shift: TimeInterval, present: Date) -> TimeInterval {
    let quarter: TimeInterval = 900
    let quarters = (present.timeIntervalSince1970 + shift) / quarter
    // The clock runs on while the ruler rests, so it stands on a mark only roughly.
    let minute: TimeInterval = 60
    let tolerance = minute / quarter
    let mark =
      switch direction {
      case .earlier: (quarters - tolerance).rounded(.up) - 1
      case .later: (quarters + tolerance).rounded(.down) + 1
      }
    let next = mark * quarter - present.timeIntervalSince1970
    return shift * next < 0 || abs(next) < minute ? 0 : next
  }

  enum StepDirection {
    case earlier
    case later
  }
}

extension Calendar {

  /// Names the day of a moved sky, unless it is that of `present`.
  nonisolated func dayName(of skyDate: Date, present: Date) -> LocalizedStringResource? {
    if isDate(skyDate, inSameDayAs: present) {
      nil
    } else if skyDate < present {
      "Yesterday"
    } else {
      "Tomorrow"
    }
  }
}
