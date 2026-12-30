import Foundation

/// The named part of the day that the light is showing.
nonisolated enum SkyMoment: Equatable, Sendable {
  case daylight
  case sunrise
  case sunset
  case dawn
  case dusk
  case moonlight
  case night

  init(sky: SkyEphemeris) {
    let isRising = sky.sun.azimuth < 180
    switch sky.sun.altitude {
    case 7...:
      self = .daylight
    case -0.833..<7:
      self = isRising ? .sunrise : .sunset
    case -6 ..< -0.833:
      self = isRising ? .dawn : .dusk
    default:
      self = sky.moon.altitude > -0.833 ? .moonlight : .night
    }
  }

  func summary(sky: SkyEphemeris, locale: Locale = .current) -> LocalizedStringResource {
    switch self {
    case .daylight, .sunrise, .sunset:
      "The sun is \(Self.degrees(sky.sun.altitude, locale: locale)) above the horizon"
    case .dawn, .dusk:
      "The sun is \(Self.degrees(-sky.sun.altitude, locale: locale)) below the horizon"
    case .moonlight:
      "The moon is \(sky.moonAppearance.illuminatedFraction.formatted(.percent.precision(.fractionLength(0)).locale(locale))) lit"
    case .night:
      "The moon is below the horizon"
    }
  }

  private static func degrees(_ value: Double, locale: Locale) -> String {
    Measurement(value: max(value, 0), unit: UnitAngle.degrees)
      .formatted(
        .measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(0)))
          .locale(locale)
      )
  }
}
