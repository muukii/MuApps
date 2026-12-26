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

  var title: LocalizedStringResource {
    switch self {
    case .daylight: "Daylight"
    case .sunrise: "Sunrise"
    case .sunset: "Sunset"
    case .dawn: "Dawn"
    case .dusk: "Dusk"
    case .moonlight: "Moonlight"
    case .night: "Night"
    }
  }

  func summary(sky: SkyEphemeris) -> LocalizedStringResource {
    switch self {
    case .daylight, .sunrise, .sunset:
      "The sun is \(Self.degrees(sky.sun.altitude)) above the horizon"
    case .dawn, .dusk:
      "The sun is \(Self.degrees(-sky.sun.altitude)) below the horizon"
    case .moonlight:
      "The moon is \(sky.moonAppearance.illuminatedFraction.formatted(.percent.precision(.fractionLength(0)))) lit"
    case .night:
      "The moon has not risen"
    }
  }

  private static func degrees(_ value: Double) -> String {
    Measurement(value: max(value, 0), unit: UnitAngle.degrees)
      .formatted(.measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(0))))
  }
}
