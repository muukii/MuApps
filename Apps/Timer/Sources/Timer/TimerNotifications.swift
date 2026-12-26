import Foundation
import UserNotifications

actor TimerNotifications {

  protocol Center: Sendable {

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
    func removeAllPendingNotificationRequests()
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])

  }

  private let center: any Center
  private let now: @Sendable () -> Date
  private var generation = 0

  init(
    center: any Center = UNUserNotificationCenter.current(),
    now: @escaping @Sendable () -> Date = { .now }
  ) {
    self.center = center
    self.now = now
  }

  func update(for session: TimerSession) async -> String? {
    // Completion preserves the run even when SwiftUI cancels its previous task.
    if case .finished = session.phase { return nil }
    generation += 1
    let currentGeneration = generation
    center.removeAllPendingNotificationRequests()

    guard case .running(let deadline) = session.phase else { return nil }

    do {
      let isAuthorized = try await center.requestAuthorization(options: [.alert, .sound])
      guard currentGeneration == generation else { return nil }
      guard isAuthorized else {
        return "Notifications are off. Keep Timer open to see when it finishes."
      }

      var interval = deadline.timeIntervalSince(now())
      if interval <= 0 {
        interval = 1
      }
      let content = UNMutableNotificationContent()
      content.title = "Time’s up"
      content.body = "Your \(session.duration.timerText) timer has finished."
      content.sound = .default
      let identifier = UUID().uuidString
      let request = UNNotificationRequest(
        identifier: identifier,
        content: content,
        trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
      )
      try await center.add(request)
      if currentGeneration != generation {
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
      }
      return nil
    } catch {
      guard currentGeneration == generation else { return nil }
      return "The finish notification couldn’t be scheduled. Keep Timer open."
    }
  }

}

extension UNUserNotificationCenter: TimerNotifications.Center {}
