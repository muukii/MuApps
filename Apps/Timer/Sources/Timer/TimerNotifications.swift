import Foundation
import UserNotifications

actor TimerNotifications {

  private var generation = 0

  func update(for session: TimerSession) async -> String? {
    generation += 1
    let currentGeneration = generation
    let center = UNUserNotificationCenter.current()
    if case .finished = session.phase { return nil }
    center.removeAllPendingNotificationRequests()

    guard case .running(let deadline) = session.phase else { return nil }

    do {
      let isAuthorized = try await center.requestAuthorization(options: [.alert, .sound])
      guard currentGeneration == generation, !Task.isCancelled else { return nil }
      guard isAuthorized else {
        return "Notifications are off. Keep Timer open to see when it finishes."
      }

      let interval = deadline.timeIntervalSinceNow
      guard interval > 0 else { return nil }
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
      if currentGeneration != generation || Task.isCancelled {
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
      }
      return nil
    } catch {
      guard currentGeneration == generation, !Task.isCancelled else { return nil }
      return "The finish notification couldn’t be scheduled. Keep Timer open."
    }
  }

}
