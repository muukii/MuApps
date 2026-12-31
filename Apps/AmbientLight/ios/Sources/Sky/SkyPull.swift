import SwiftUI

/// What a finger does to the light: it calls the border between light and shadow
/// to itself.
nonisolated struct SkyPull {
  /// Where the border is called to, in points right and up from the center of the
  /// light.
  let place: SIMD2<Double>
  /// How much of its way there the border has come, from 0 to 1.
  let strength: Double
  /// How far the light behind the border trails the place, in points.
  var trail = SIMD2<Double>.zero
}

/// The fingers on the light, and how far the border has come to each of them.
///
/// The light is thick: the border sets off late, trails behind a finger that
/// moves, and takes its time to go back. The light behind the border trails even more. `SkyLightView` reads this in every frame,
/// so nothing has to observe it.
final class SkyFingers {

  /// How long a finger has to stay until the border sets off. A shorter touch is a
  /// tap.
  static let holdDuration = 0.35

  private struct Finger {
    let id: AnyHashable
    var isHeld = true
    var x: SpringFollower
    var y: SpringFollower
    var trailingX: SpringFollower
    var trailingY: SpringFollower
    var strength: SpringFollower
  }

  private static let coming = Spring(duration: 1.7)
  private static let trailing = Spring(duration: 3.6)
  private static let going = Spring(duration: 3.4, bounce: -0.4)

  private var fingers: [Finger] = []

  /// Takes the places of all the fingers that are on the light at `date`.
  func follow(_ places: [AnyHashable: SIMD2<Double>], at date: Date) {
    fingers.removeAll { !$0.isHeld && !Self.isSeen($0.strength.value(at: date)) }

    var newPlaces = places
    for index in fingers.indices where fingers[index].isHeld {
      let finger = fingers[index]
      if let place = newPlaces.removeValue(forKey: finger.id) {
        fingers[index].x.follow(place.x, at: date)
        fingers[index].y.follow(place.y, at: date)
        fingers[index].trailingX.follow(place.x, at: date)
        fingers[index].trailingY.follow(place.y, at: date)
      } else {
        // The border stops following, instead of going on to where the finger left.
        fingers[index].isHeld = false
        fingers[index].x.runOut(at: date)
        fingers[index].y.runOut(at: date)
        fingers[index].trailingX.follow(fingers[index].x.target, at: date)
        fingers[index].trailingY.follow(fingers[index].y.target, at: date)
        fingers[index].strength.follow(0, with: Self.going, at: date)
      }
    }

    // A new finger never takes over a border that is still going back from an
    // earlier one. The shader blends the two, so they meet without a jump.
    for (id, place) in newPlaces {
      var strength = SpringFollower(value: 0, spring: Self.coming)
      strength.follow(1, at: date + Self.holdDuration)
      fingers.append(
        Finger(
          id: id,
          x: SpringFollower(value: place.x, spring: Self.coming),
          y: SpringFollower(value: place.y, spring: Self.coming),
          trailingX: SpringFollower(value: place.x, spring: Self.trailing),
          trailingY: SpringFollower(value: place.y, spring: Self.trailing),
          strength: strength
        )
      )
    }
  }

  /// The pulls that move the light at `date`.
  func pulls(at date: Date) -> [SkyPull] {
    fingers.compactMap { finger in
      let strength = finger.strength.value(at: date)
      guard Self.isSeen(strength) else { return nil }
      let place = SIMD2(finger.x.value(at: date), finger.y.value(at: date))
      return SkyPull(
        place: place,
        strength: strength,
        trail: SIMD2(finger.trailingX.value(at: date), finger.trailingY.value(at: date)) - place
      )
    }
  }

  private static func isSeen(_ strength: Double) -> Bool {
    strength > 0.001
  }
}

// The remote of an Apple TV reports no places on the display.
#if os(iOS)
/// Lets the fingers on a view pull the light, which is centered on a display of
/// `displaySize`.
struct SkyPullGesture: ViewModifier {

  let fingers: SkyFingers
  let displaySize: CGSize
  let isEnabled: Bool

  /// The system may take a touch away without an end, and then only a gesture
  /// state is reset.
  @GestureState private var places: [SpatialEventCollection.Event.ID: CGPoint] = [:]

  func body(content: Content) -> some View {
    content
      .simultaneousGesture(
        SpatialEventGesture(coordinateSpace: .global)
          .updating($places) { events, places, _ in
            for event in events {
              places[event.id] = event.phase == .active ? event.location : nil
            }
          }
      )
      // The gesture itself stays on. One that is switched off under a finger still
      // gets the last event of the touch, but not its end, and would hold that
      // finger until the next touch.
      .onChange(of: isEnabled ? placesFromCenter : [:]) { _, places in
        fingers.follow(places, at: .now)
      }
  }

  /// In points right and up from the center of the light.
  private var placesFromCenter: [AnyHashable: SIMD2<Double>] {
    let pairs = places.map { id, place in
      (
        AnyHashable(id),
        SIMD2(place.x - displaySize.width / 2, displaySize.height / 2 - place.y)
      )
    }
    return Dictionary(uniqueKeysWithValues: pairs)
  }
}
#endif
