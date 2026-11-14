import Foundation
import Testing
import UserNotifications
import os

@testable import Timer

@MainActor
struct TimerNotificationsTests {

  private let now = Date(timeIntervalSinceReferenceDate: 10_000)

  @Test(arguments: [0.25, 10.0])
  func schedulesOneNotificationAtTheDeadline(interval: TimeInterval) async throws {
    let now = now
    let schedulingTime = now.addingTimeInterval(10 - interval)
    let center = NotificationCenter()
    let notifications = TimerNotifications(center: center, now: { schedulingTime })
    var session = TimerSession()
    session.setDuration(seconds: 10)
    session.toggle(at: now)

    #expect(await notifications.update(for: session) == nil)
    let request = try #require(center.requests.first)
    #expect(center.requests.count == 1)
    #expect(request.interval == interval)
    #expect(request.hasSound)

    session.refresh(at: now.addingTimeInterval(10))
    #expect(await notifications.update(for: session) == nil)
    #expect(center.requests.count == 1)
  }

  @Test(arguments: [false, true])
  func permissionGrantedAfterDeadlineSchedulesOnce(finishBeforeAuthorization: Bool) async throws {
    let authorization = Authorization()
    let center = NotificationCenter(authorize: { try await authorization.request() })
    let afterDeadline = now.addingTimeInterval(3)
    let notifications = TimerNotifications(center: center, now: { afterDeadline })
    var session = TimerSession()
    session.setDuration(seconds: 1)
    session.toggle(at: now)
    let running = session
    let update = Task { await notifications.update(for: running) }
    await authorization.waitUntilRequested()

    if finishBeforeAuthorization {
      session.refresh(at: afterDeadline)
      update.cancel()
      #expect(await notifications.update(for: session) == nil)
    }
    await authorization.respond(.success(true))
    #expect(await update.value == nil)
    session.refresh(at: afterDeadline)
    #expect(await notifications.update(for: session) == nil)
    #expect(await notifications.update(for: session) == nil)

    let request = try #require(center.requests.first)
    #expect(center.requests.count == 1)
    #expect(request.interval == 1)
    #expect(request.body == "Your 0:01 timer has finished.")

    session.stop()
    #expect(await notifications.update(for: session) == nil)
    #expect(center.requests.isEmpty)
  }

  @Test(arguments: [false, true])
  func invalidatedRunDoesNotNotifyAfterAuthorization(pause: Bool) async {
    let authorization = Authorization()
    let center = NotificationCenter(authorize: { try await authorization.request() })
    let afterDeadline = now.addingTimeInterval(30)
    let notifications = TimerNotifications(center: center, now: { afterDeadline })
    var session = TimerSession()
    session.setDuration(seconds: 10)
    session.toggle(at: now)
    let running = session
    let update = Task { await notifications.update(for: running) }
    await authorization.waitUntilRequested()

    if pause {
      session.toggle(at: now.addingTimeInterval(2))
    } else {
      session.stop()
    }
    update.cancel()
    #expect(await notifications.update(for: session) == nil)
    await authorization.respond(.success(true))
    #expect(await update.value == nil)
    #expect(center.requests.isEmpty)
  }

  @Test func replacedRunDoesNotNotifyAfterAuthorization() async throws {
    let authorization = Authorization()
    let center = NotificationCenter(authorize: { try await authorization.request() })
    let later = now.addingTimeInterval(3)
    let notifications = TimerNotifications(center: center, now: { later })
    var session = TimerSession()
    session.setDuration(seconds: 1)
    session.toggle(at: now)
    let firstRun = session
    let firstUpdate = Task { await notifications.update(for: firstRun) }
    await authorization.waitUntilRequested()

    session.refresh(at: later)
    firstUpdate.cancel()
    #expect(await notifications.update(for: session) == nil)
    session.setDuration(seconds: 60)
    session.toggle(at: later)
    let secondRun = session
    let secondUpdate = Task { await notifications.update(for: secondRun) }
    await authorization.waitUntilRequested()
    await authorization.respond(.success(true))
    #expect(await firstUpdate.value == nil)
    #expect(await secondUpdate.value == nil)

    let request = try #require(center.requests.first)
    #expect(center.requests.count == 1)
    #expect(request.body == "Your 1:00 timer has finished.")
    #expect(request.interval == 60)
  }

  @Test func deniedPermissionExplainsWhyNotificationIsUnavailable() async {
    let now = now
    let center = NotificationCenter(authorize: { false })
    let notifications = TimerNotifications(center: center, now: { now })
    var session = TimerSession()
    session.toggle(at: now)

    #expect(
      await notifications.update(for: session)
        == "Notifications are off. Keep Timer open to see when it finishes.")
    #expect(center.requests.isEmpty)
  }

}

private final class NotificationCenter: TimerNotifications.Center {

  struct Request: Sendable {

    let identifier: String
    let interval: TimeInterval?
    let body: String
    let hasSound: Bool

  }

  private let authorize: @Sendable () async throws -> Bool
  private let storage = OSAllocatedUnfairLock(initialState: [Request]())

  var requests: [Request] {
    storage.withLock { $0 }
  }

  init(authorize: @escaping @Sendable () async throws -> Bool = { true }) {
    self.authorize = authorize
  }

  func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
    try await authorize()
  }

  func add(_ request: UNNotificationRequest) async throws {
    let snapshot = Request(
      identifier: request.identifier,
      interval: (request.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval,
      body: request.content.body,
      hasSound: request.content.sound != nil
    )
    storage.withLock { $0.append(snapshot) }
  }

  func removeAllPendingNotificationRequests() {
    storage.withLock { $0.removeAll() }
  }

  func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
    storage.withLock { requests in
      requests.removeAll { identifiers.contains($0.identifier) }
    }
  }

}

private actor Authorization {

  private let requested = AsyncStream<Void>.makeStream()
  private var responses: [CheckedContinuation<Bool, any Error>] = []

  func request() async throws -> Bool {
    try await withCheckedThrowingContinuation { continuation in
      responses.append(continuation)
      requested.continuation.yield(())
    }
  }

  func waitUntilRequested() async {
    for await _ in requested.stream {
      return
    }
  }

  func respond(_ result: Result<Bool, any Error>) {
    let responses = responses
    self.responses.removeAll()
    for continuation in responses {
      continuation.resume(with: result)
    }
  }

}
