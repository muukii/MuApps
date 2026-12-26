#if DEBUG
  import SwiftUI

  private struct TimerPreview: View {

    private let session: TimerSession

    init(phase: TimerSession.Phase) {
      var session = TimerSession()
      let now = Date(timeIntervalSinceReferenceDate: 0)
      switch phase {
      case .ready:
        break
      case .running(let deadline):
        session.toggle(at: deadline.addingTimeInterval(-session.duration))
      case .paused(let remaining):
        session.toggle(at: now.addingTimeInterval(remaining - session.duration))
        session.toggle(at: now)
      case .finished:
        session.toggle(at: now.addingTimeInterval(-1200))
        session.refresh(at: now)
      }
      self.session = session
    }

    var body: some View {
      ScrollView {
        TimerContent(
          session: session,
          now: Date(timeIntervalSinceReferenceDate: 0),
          onSetDuration: {},
          onToggle: {},
          onStop: {}
        )
        .padding(TimerStyle.gutter)
        .frame(maxWidth: TimerStyle.maximumWidth)
        .frame(maxWidth: .infinity)
      }
      .background(TimerStyle.background)
      .preferredColorScheme(.dark)
    }

  }

  #Preview("Timer / Ready") {
    TimerPreview(phase: .ready)
  }

  #Preview("Timer / Running · 16:15") {
    TimerPreview(phase: .running(deadline: .init(timeIntervalSinceReferenceDate: 975)))
  }

  #Preview("Timer / Paused") {
    TimerPreview(phase: .paused(remaining: 975))
  }

  #Preview("Timer / Finished") {
    TimerPreview(phase: .finished)
  }

  #Preview("Timer / Large text") {
    TimerPreview(phase: .ready)
      .environment(\.dynamicTypeSize, .accessibility3)
  }
#endif
