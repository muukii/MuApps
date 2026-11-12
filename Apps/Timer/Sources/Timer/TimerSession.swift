import Foundation

struct TimerSession: Codable, Equatable {

  enum Phase: Codable, Equatable {
    case ready
    case running(deadline: Date)
    case paused(remaining: TimeInterval)
    case finished
  }

  static let durationRange = 1...86_399
  private(set) var duration: TimeInterval = 20 * 60
  private(set) var phase: Phase = .ready

  var isRunning: Bool {
    switch phase {
    case .running: true
    case .ready, .paused, .finished: false
    }
  }

  var canSetDuration: Bool {
    switch phase {
    case .ready, .finished: true
    case .running, .paused: false
    }
  }

  var status: String {
    switch phase {
    case .ready: "Ready"
    case .running: "Running"
    case .paused: "Paused"
    case .finished: "Finished"
    }
  }

  var primaryAction: String {
    switch phase {
    case .ready: "Start timer"
    case .running: "Pause timer"
    case .paused: "Resume timer"
    case .finished: "Start again"
    }
  }

  func remaining(at now: Date) -> TimeInterval {
    switch phase {
    case .ready: duration
    case .running(let deadline): max(0, deadline.timeIntervalSince(now))
    case .paused(let remaining): remaining
    case .finished: 0
    }
  }

  func progress(at now: Date) -> Double {
    min(1, max(0, remaining(at: now) / duration))
  }

  mutating func setDuration(seconds: Int) {
    guard canSetDuration else { return }
    duration = TimeInterval(
      min(Self.durationRange.upperBound, max(Self.durationRange.lowerBound, seconds)))
    phase = .ready
  }

  mutating func toggle(at now: Date) {
    switch phase {
    case .ready, .finished:
      phase = .running(deadline: now.addingTimeInterval(duration))
    case .running:
      let remaining = remaining(at: now)
      if remaining > 0 {
        phase = .paused(remaining: remaining)
      } else {
        phase = .finished
      }
    case .paused(let remaining):
      phase = .running(deadline: now.addingTimeInterval(remaining))
    }
  }

  mutating func stop() {
    phase = .ready
  }

  mutating func refresh(at now: Date) {
    switch phase {
    case .running(let deadline) where deadline <= now:
      phase = .finished
    case .running, .ready, .paused, .finished:
      break
    }
  }

  static func load(from defaults: UserDefaults = .standard, now: Date = .now) -> Self {
    guard let data = defaults.data(forKey: "timer.session"),
      var session = try? JSONDecoder().decode(Self.self, from: data),
      session.duration.isFinite,
      (1...86_399).contains(session.duration)
    else {
      return .init()
    }
    switch session.phase {
    case .paused(let remaining):
      guard remaining.isFinite, remaining > 0, remaining <= session.duration else { return .init() }
    case .running(let deadline):
      guard deadline.timeIntervalSinceReferenceDate.isFinite else { return .init() }
    case .ready, .finished:
      break
    }
    session.refresh(at: now)
    return session
  }

  func save(to defaults: UserDefaults = .standard) {
    defaults.set(try? JSONEncoder().encode(self), forKey: "timer.session")
  }

}

extension TimeInterval {

  nonisolated var timerText: String {
    let seconds = max(0, Int(ceil(self)))
    if seconds >= 3600 {
      return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
  }

}
