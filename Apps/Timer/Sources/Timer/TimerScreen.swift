import SwiftUI

struct TimerScreen: View {

  @Environment(\.scenePhase) private var scenePhase
  @State private var session = TimerSession.load()
  @State private var isShowingDuration = false
  @State private var notificationMessage: String?
  @State private var notifications = TimerNotifications()

  var body: some View {
    GeometryReader { geometry in
      ScrollView {
        TimelineView(.animation(minimumInterval: 0.2, paused: !session.isRunning)) { context in
          TimerContent(
            session: session,
            now: context.date,
            notificationMessage: notificationMessage,
            onSetDuration: { isShowingDuration = true },
            onToggle: { session.toggle(at: .now) },
            onStop: { session.stop() }
          )
        }
        .frame(maxWidth: TimerStyle.maximumWidth)
        .padding(.horizontal, TimerStyle.gutter)
        .padding(.vertical, TimerStyle.verticalInset)
        .frame(maxWidth: .infinity, minHeight: geometry.size.height)
      }
      .scrollBounceBehavior(.basedOnSize)
    }
    .background(TimerStyle.background.ignoresSafeArea())
    .sheet(isPresented: $isShowingDuration) {
      DurationSheet(seconds: Int(session.duration)) { seconds in
        session.setDuration(seconds: seconds)
      }
      .preferredColorScheme(.dark)
    }
    .onChange(of: session) { _, value in
      value.save()
    }
    .task(id: session) {
      let message = await notifications.update(for: session)
      guard !Task.isCancelled else { return }
      notificationMessage = message
    }
    .task(id: shouldRefresh) {
      guard shouldRefresh else { return }
      while !Task.isCancelled {
        session.refresh(at: .now)
        do {
          try await Task.sleep(for: .milliseconds(200))
        } catch {
          return
        }
      }
    }
  }

  private var shouldRefresh: Bool {
    guard case .active = scenePhase else { return false }
    return session.isRunning
  }

}

struct TimerContent: View {

  @Environment(\.accessibilityReduceMotion) private var reducesMotion
  @ScaledMetric(relativeTo: .largeTitle) private var timeSize = TimerStyle.timeSize

  private let session: TimerSession
  private let now: Date
  private let notificationMessage: String?
  private let onSetDuration: @MainActor @Sendable () -> Void
  private let onToggle: @MainActor @Sendable () -> Void
  private let onStop: @MainActor @Sendable () -> Void

  init(
    session: TimerSession,
    now: Date,
    notificationMessage: String? = nil,
    onSetDuration: @escaping @MainActor @Sendable () -> Void,
    onToggle: @escaping @MainActor @Sendable () -> Void,
    onStop: @escaping @MainActor @Sendable () -> Void
  ) {
    self.session = session
    self.now = now
    self.notificationMessage = notificationMessage
    self.onSetDuration = onSetDuration
    self.onToggle = onToggle
    self.onStop = onStop
  }

  var body: some View {
    VStack(spacing: TimerStyle.sectionGap) {
      VStack(alignment: .leading, spacing: TimerStyle.smallGap) {
        ViewThatFits(in: .horizontal) {
          HStack {
            Text("Timer")
            Spacer()
            Text(session.status)
          }
          VStack(alignment: .leading, spacing: TimerStyle.smallGap) {
            Text("Timer")
            Text(session.status)
          }
        }
        .font(TimerStyle.labelFont)
        .foregroundStyle(TimerStyle.secondary)

        if session.canSetDuration {
          Button(action: onSetDuration) {
            timeDisplay
              .contentShape(.rect)
          }
          .accessibilityLabel("Set timer duration")
          .accessibilityValue(accessibleTime)
          .accessibilityHint("Opens hours, minutes, and seconds")
          .accessibilityIdentifier("timer.duration")
        } else {
          timeDisplay
            .accessibilityLabel("Time remaining")
            .accessibilityValue(accessibleTime)
        }
      }

      TimerDial(progress: session.progress(at: now), isRunning: session.isRunning, action: onToggle)
        .accessibilityLabel(session.primaryAction)
        .accessibilityValue(session.status)
        .accessibilityIdentifier("timer.toggle")

      VStack(spacing: TimerStyle.controlGap) {
        Button(action: onStop) {
          Text("Stop")
            .font(TimerStyle.actionFont)
            .frame(maxWidth: .infinity)
            .frame(minHeight: TimerStyle.buttonHeight)
            .background(TimerStyle.stop, in: .rect(cornerRadius: TimerStyle.buttonRadius))
            .contentShape(.rect(cornerRadius: TimerStyle.buttonRadius))
        }
        .disabled(isReady)
        .opacity(isReady ? 0.5 : 1)
        .accessibilityHint("Resets to the selected duration")
        .accessibilityIdentifier("timer.stop")

        if session.canSetDuration {
          Text("Tap the time to set a duration")
            .font(TimerStyle.labelFont)
            .foregroundStyle(TimerStyle.secondary)
            .multilineTextAlignment(.center)
        }
        if let notificationMessage {
          Text(notificationMessage)
            .font(TimerStyle.labelFont)
            .foregroundStyle(TimerStyle.secondary)
            .multilineTextAlignment(.center)
        }
      }
    }
    .foregroundStyle(TimerStyle.foreground)
    .buttonStyle(TimerButtonStyle())
    .animation(reducesMotion ? nil : TimerStyle.stateMotion, value: session.phase)
  }

  private var timeDisplay: some View {
    Text(session.remaining(at: now).timerText)
      .font(.system(size: timeSize, weight: .light).monospacedDigit())
      .lineLimit(1)
      .minimumScaleFactor(0.3)
      .frame(maxWidth: .infinity, minHeight: TimerStyle.minimumTarget, alignment: .leading)
      .contentTransition(.identity)
      .accessibilityIdentifier("timer.remaining")
  }

  private var accessibleTime: String {
    Duration.seconds(ceil(session.remaining(at: now)))
      .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
  }

  private var isReady: Bool {
    if case .ready = session.phase { return true }
    return false
  }

}

struct TimerDial: View {

  private let progress: Double
  private let isRunning: Bool
  private let action: @MainActor @Sendable () -> Void

  init(
    progress: Double,
    isRunning: Bool,
    action: @escaping @MainActor @Sendable () -> Void
  ) {
    self.progress = progress
    self.isRunning = isRunning
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      GeometryReader { geometry in
        let scale = geometry.size.width / TimerStyle.dialReferenceSize
        let inset = TimerStyle.ringInset * scale
        let lineWidth = TimerStyle.ringWidth * scale

        ZStack {
          RoundedRectangle(cornerRadius: TimerStyle.faceRadius)
            .fill(TimerStyle.face)
          Circle()
            .fill(TimerStyle.background)
            .padding(inset + lineWidth / 2)
          Circle()
            .stroke(TimerStyle.track, lineWidth: lineWidth)
            .padding(inset)
          Circle()
            .trim(from: 1 - progress, to: 1)
            .stroke(TimerStyle.accent, style: .init(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .padding(inset)
          Image(systemName: isRunning ? "pause.fill" : "play.fill")
            .font(.system(size: TimerStyle.symbolSize * scale, weight: .semibold))
            .foregroundStyle(TimerStyle.foreground)
            .contentTransition(.identity)
        }
      }
      .aspectRatio(1, contentMode: .fit)
      .contentShape(.rect(cornerRadius: TimerStyle.faceRadius))
    }
  }

}

private struct DurationSheet: View {

  @Environment(\.dismiss) private var dismiss
  @State private var hours: Int
  @State private var minutes: Int
  @State private var seconds: Int
  private let onSet: @MainActor @Sendable (Int) -> Void

  init(seconds: Int, onSet: @escaping @MainActor @Sendable (Int) -> Void) {
    _hours = .init(initialValue: seconds / 3600)
    _minutes = .init(initialValue: seconds / 60 % 60)
    _seconds = .init(initialValue: seconds % 60)
    self.onSet = onSet
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          Picker("Hours", selection: $hours) {
            ForEach(0..<24) { Text("\($0)").tag($0) }
          }
          Picker("Minutes", selection: $minutes) {
            ForEach(0..<60) { Text("\($0)").tag($0) }
          }
          Picker("Seconds", selection: $seconds) {
            ForEach(0..<60) { Text("\($0)").tag($0) }
          }
        } footer: {
          Text("Choose between 1 second and 23 hours, 59 minutes, 59 seconds.")
        }
        LabeledContent("Duration", value: TimeInterval(totalSeconds).timerText)
      }
      .navigationTitle("Set duration")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Set") {
            onSet(totalSeconds)
            dismiss()
          }
          .disabled(totalSeconds == 0)
          .accessibilityIdentifier("timer.duration.set")
        }
      }
    }
    .tint(TimerStyle.accent)
  }

  private var totalSeconds: Int {
    hours * 3600 + minutes * 60 + seconds
  }

}
