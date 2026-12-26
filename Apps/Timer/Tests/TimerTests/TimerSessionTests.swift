import Foundation
import Testing

@testable import Timer

@MainActor
struct TimerSessionTests {

  private let now = Date(timeIntervalSinceReferenceDate: 10_000)

  @Test func startsWithTwentyMinutes() {
    let session = TimerSession()
    #expect(session.duration == 1200)
    #expect(session.phase == .ready)
    #expect(session.remaining(at: now) == 1200)
    #expect(session.progress(at: now) == 1)
    #expect(session.canSetDuration)
  }

  @Test func countsFromDeadlineInsteadOfTicks() {
    var session = TimerSession()
    session.toggle(at: now)
    #expect(session.phase == .running(deadline: now.addingTimeInterval(1200)))
    #expect(session.remaining(at: now.addingTimeInterval(225)) == 975)
    #expect(session.remaining(at: now.addingTimeInterval(10_000)) == 0)
    #expect(session.progress(at: now.addingTimeInterval(-100)) == 1)
    #expect(session.progress(at: now.addingTimeInterval(10_000)) == 0)
  }

  @Test func pauseAndResumePreserveFractionalSeconds() {
    var session = TimerSession()
    session.toggle(at: now)
    session.toggle(at: now.addingTimeInterval(225.5))
    #expect(session.phase == .paused(remaining: 974.5))
    #expect(session.remaining(at: now.addingTimeInterval(5000)) == 974.5)
    session.toggle(at: now.addingTimeInterval(5000))
    #expect(session.remaining(at: now.addingTimeInterval(5001)) == 973.5)
    #expect(session.isRunning)
  }

  @Test func stopResetsWithoutChangingSelectedDuration() {
    var session = TimerSession()
    session.setDuration(seconds: 90)
    session.toggle(at: now)
    session.toggle(at: now.addingTimeInterval(10))
    session.stop()
    #expect(session.phase == .ready)
    #expect(session.duration == 90)
    #expect(session.remaining(at: now) == 90)
  }

  @Test func completionAndRestartUseTheFullDuration() {
    var session = TimerSession()
    session.setDuration(seconds: 1)
    session.toggle(at: now)
    session.refresh(at: now.addingTimeInterval(0.99))
    #expect(session.isRunning)
    session.refresh(at: now.addingTimeInterval(1))
    #expect(session.phase == .finished)
    #expect(session.remaining(at: now) == 0)
    #expect(session.progress(at: now) == 0)
    session.refresh(at: now.addingTimeInterval(50))
    #expect(session.phase == .finished)
    session.toggle(at: now.addingTimeInterval(50))
    #expect(session.remaining(at: now.addingTimeInterval(50)) == 1)
  }

  @Test func pauseAtDeadlineFinishesInsteadOfCreatingZeroLengthPause() {
    var session = TimerSession()
    session.toggle(at: now)
    session.toggle(at: now.addingTimeInterval(1200))
    #expect(session.phase == .finished)
  }

  @Test func durationCannotChangeWhileRunningOrPaused() {
    var session = TimerSession()
    session.toggle(at: now)
    session.setDuration(seconds: 10)
    #expect(session.duration == 1200)
    session.toggle(at: now.addingTimeInterval(10))
    session.setDuration(seconds: 10)
    #expect(session.duration == 1200)
    #expect(!session.canSetDuration)
  }

  @Test(arguments: [-100, 0, 1, 59, 60, 3600, 86_399, 86_400, Int.max])
  func durationIsBounded(seconds: Int) {
    var session = TimerSession()
    session.setDuration(seconds: seconds)
    #expect(session.duration == TimeInterval(min(86_399, max(1, seconds))))
  }

  @Test func rapidActionsAlwaysUseTheLatestState() {
    var session = TimerSession()
    for _ in 0..<100 {
      session.toggle(at: now)
      session.toggle(at: now.addingTimeInterval(0.25))
      session.stop()
    }
    session.toggle(at: now)
    #expect(session.phase == .running(deadline: now.addingTimeInterval(1200)))
  }

  @Test func persistedRunningSessionContinuesAndExpiresWhileClosed() throws {
    let suite = "TimerTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var session = TimerSession()
    session.toggle(at: now)
    session.save(to: defaults)
    let restored = TimerSession.load(from: defaults, now: now.addingTimeInterval(225))
    #expect(restored.isRunning)
    #expect(restored.remaining(at: now.addingTimeInterval(225)) == 975)
    let expired = TimerSession.load(from: defaults, now: now.addingTimeInterval(1300))
    #expect(expired.phase == .finished)
  }

  @Test func persistedPausedSessionDoesNotAdvance() throws {
    let suite = "TimerTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var session = TimerSession()
    session.toggle(at: now)
    session.toggle(at: now.addingTimeInterval(30))
    session.save(to: defaults)
    let restored = TimerSession.load(from: defaults, now: now.addingTimeInterval(5000))
    #expect(restored.phase == .paused(remaining: 1170))
  }

  @Test func pausedSessionRestoresAfterClockMovesBackward() throws {
    let suite = "TimerTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var session = TimerSession()
    session.setDuration(seconds: 300)
    session.toggle(at: now)
    session.toggle(at: now.addingTimeInterval(-60))
    #expect(session.phase == .paused(remaining: 360))
    session.save(to: defaults)

    var restored = TimerSession.load(from: defaults, now: now.addingTimeInterval(5000))
    #expect(restored == session)
    restored.toggle(at: now.addingTimeInterval(5000))
    #expect(restored.remaining(at: now.addingTimeInterval(5001)) == 359)
    #expect(restored.duration == 300)
  }

  @Test func missingAndCorruptStorageFallBackToReady() throws {
    let suite = "TimerTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(TimerSession.load(from: defaults).phase == .ready)
    defaults.set(Data("broken".utf8), forKey: "timer.session")
    #expect(TimerSession.load(from: defaults).phase == .ready)
    let data = try JSONEncoder().encode(TimerSession())
    var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    json["duration"] = 0
    defaults.set(try JSONSerialization.data(withJSONObject: json), forKey: "timer.session")
    #expect(TimerSession.load(from: defaults).duration == 1200)
  }

  @Test(arguments: [
    (0.0, "0:00"), (0.01, "0:01"), (59.01, "1:00"),
    (975.0, "16:15"), (3600.0, "1:00:00"), (86_399.0, "23:59:59"),
  ])
  func formatsRemainingTimeWithoutDisplayingZeroEarly(value: (TimeInterval, String)) {
    #expect(value.0.timerText == value.1)
  }

}
