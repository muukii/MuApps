import Foundation
import Testing
import simd

@testable import AmbientLight

/// How the border comes to the fingers on the light, and goes back.
@MainActor
struct SkyPullTests {

  private let start = Date(timeIntervalSinceReferenceDate: 0)

  @Test func tapsLeaveTheLightStill() {
    let fingers = SkyFingers()
    fingers.follow(["finger": [100, 50]], at: start)
    fingers.follow([:], at: start + SkyFingers.holdDuration)
    for time in stride(from: 0, through: 20, by: 0.05) {
      #expect(fingers.pulls(at: start + time).isEmpty)
    }
  }

  @Test func borderComesSlowlyAndNeverPassesTheFinger() {
    let fingers = SkyFingers()
    fingers.follow(["finger": [100, 50]], at: start)
    var previous = 0.0
    for time in stride(from: 0, through: 10, by: 0.05) {
      let strength = fingers.pulls(at: start + time).first?.strength ?? 0
      #expect(strength >= previous && strength <= 1)
      if time < 0.5 { #expect(strength < 0.2) }
      previous = strength
    }
    #expect(previous > 0.99)
  }

  @Test func borderTrailsAFingerThatMoves() {
    let fingers = SkyFingers()
    var previous = -100.0
    // From the lower left to the upper right within a second, and then at rest.
    for frame in 0...600 {
      let date = start + Double(frame) / 60
      let finger = min(-100 + 200 * Double(frame) / 60, 100)
      fingers.follow(["finger": [finger, 2 * finger]], at: date)
      guard let pull = fingers.pulls(at: date).first else { continue }
      #expect(pull.place.x >= previous - 0.001 && pull.place.x <= finger + 0.001)
      #expect(abs(pull.place.y - 2 * pull.place.x) < 0.001)
      if frame == 60 { #expect(pull.place.x < 40) }
      previous = pull.place.x
    }
    #expect(previous > 99)
  }

  @Test func lightBehindTheBorderTrailsEvenMore() throws {
    let fingers = SkyFingers()
    for frame in 0...60 {
      fingers.follow(["finger": [3 * Double(frame), 0]], at: start + Double(frame) / 60)
    }
    let moving = try #require(fingers.pulls(at: start + 1).first)
    #expect(moving.trail.x < -20 && abs(moving.trail.y) < 0.001)
    // It catches up while the finger rests, and also after it has left.
    let resting = try #require(fingers.pulls(at: start + 8).first)
    #expect(abs(resting.trail.x) < 1)
    fingers.follow([:], at: start + 1)
    let left = try #require(fingers.pulls(at: start + 5).first)
    #expect(abs(left.trail.x) < 5)
  }

  @Test func borderStopsFollowingAFingerThatLeaves() throws {
    let fingers = SkyFingers()
    // The finger leaves at full speed, after 300 points to the right and up.
    for frame in 0...30 {
      let place = 10 * Double(frame)
      fingers.follow(["finger": [place, place]], at: start + Double(frame) / 60)
    }
    let release = start + 0.5
    var previous = try #require(fingers.pulls(at: release).first).place
    let limit = previous.max() + 0.25 * (300 - previous.max())
    fingers.follow([:], at: release)
    // It comes to a soft stop and never turns back.
    for time in stride(from: 0, through: 5, by: 0.05) {
      let place = try #require(fingers.pulls(at: release + time).first).place
      #expect(place.x >= previous.x - 0.001 && place.y >= previous.y - 0.001)
      #expect(place.max() < limit)
      previous = place
    }
  }

  /// The place stays, so the border goes back straight.
  @Test func borderGoesBackForGood() {
    let fingers = SkyFingers()
    fingers.follow(["finger": [100, 50]], at: start)
    let release = start + 5
    fingers.follow([:], at: release)
    var previous = 1.0
    for time in stride(from: 0, through: 20, by: 0.05) {
      let pull = fingers.pulls(at: release + time).first
      let strength = pull?.strength ?? 0
      #expect(strength <= previous && strength >= 0)
      if let pull { #expect(simd_distance(pull.place, [100, 50]) < 0.001) }
      if time < 0.5 { #expect(strength > 0.8) }
      if time > 6 { #expect(strength < 0.05) }
      previous = strength
    }
    #expect(fingers.pulls(at: release + 20).isEmpty)
    // Also when someone sets the clock of the device back.
    #expect(fingers.pulls(at: start - 3_600).isEmpty)
  }

  /// Touching and letting go again and again, also before the border has come or gone.
  @Test func borderNeverJumps() {
    let fingers = SkyFingers()
    var touches = [0, 0.4, 0.6, 1.1, 1.2, 4, 5, 5.3, 6, 9, 9.1, 9.2]
    var isTouched = false
    var previous = 0.0
    for frame in 0...1_800 {
      let time = Double(frame) / 120
      if let next = touches.first, next <= time {
        touches.removeFirst()
        isTouched.toggle()
        fingers.follow(isTouched ? ["finger": [time * 10, 50]] : [:], at: start + time)
      }
      let strength = fingers.pulls(at: start + time).map(\.strength).reduce(0, +)
      #expect(abs(strength - previous) < 0.02)
      previous = strength
    }

    // The last finger comes while the border still goes back, and stays.
    fingers.follow(["finger": [200, 50]], at: start + 15)
    #expect(fingers.pulls(at: start + 18).contains { $0.place == [200, 50] && $0.strength > 0.9 })
  }

  @Test func eachFingerHasItsOwnPull() throws {
    let fingers = SkyFingers()
    fingers.follow(["first": [-100, 50]], at: start)
    fingers.follow(["first": [-100, 50], "second": [100, -50]], at: start + 1)
    #expect(fingers.pulls(at: start + 6).map(\.place) == [[-100, 50], [100, -50]])

    fingers.follow(["second": [100, -50]], at: start + 6)
    let pulls = fingers.pulls(at: start + 8)
    try #require(pulls.count == 2)
    #expect(pulls[0].strength < 0.5)
    #expect(pulls[1].strength > 0.99)
  }
}
