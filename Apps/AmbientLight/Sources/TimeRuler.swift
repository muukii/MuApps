import SwiftUI

/// Moves the sky to another time, by dragging a ruler of the hours.
///
/// The ruler is a system scroll view, so it follows the finger, coasts and can
/// be caught again like any other. Its marks lie at real clock times and pass
/// under a fixed line, which points at the time the light shows.
struct TimeRuler: View {

  let clock: SkyClock
  /// Called on each use with whether the ruler is still moving.
  let onUse: @MainActor @Sendable (_ isMoving: Bool) -> Void

  @State private var position: ScrollPosition
  @State private var isMoving = false

  init(clock: SkyClock, onUse: @escaping @MainActor @Sendable (_ isMoving: Bool) -> Void) {
    self.clock = clock
    self.onUse = onUse
    _position = State(initialValue: ScrollPosition(y: RulerScale.offset(for: clock.shift)))
  }

  var body: some View {
    // The present moves on while the ruler rests.
    TimelineView(.periodic(from: .now, by: 1)) { _ in
      let skyDate = clock.skyDate()

      HStack(alignment: .shownTime, spacing: 8) {
        VStack(alignment: .trailing, spacing: 8) {
          TimeLabel(skyDate: skyDate, present: clock.present())
            .alignmentGuide(.shownTime) { $0[VerticalAlignment.center] }

          if clock.isShifted {
            Button("Now", systemImage: "arrow.uturn.backward", action: returnToNow)
              .font(.subheadline.weight(.medium))
              .buttonStyle(.glass)
              .controlSize(.large)
              .accessibilityIdentifier("light.time.now")
              .transition(.opacity)
          }
        }
        .animation(.smooth(duration: 0.3), value: clock.isShifted)

        ruler(skyDate: skyDate)
      }
    }
    .sensoryFeedback(.selection, trigger: Int((clock.shift / 900).rounded()))
  }

  private func ruler(skyDate: Date) -> some View {
    GeometryReader { geometry in
      ScrollView {
        Color.clear
          .frame(height: RulerScale.length + geometry.size.height)
      }
      .scrollIndicators(.hidden)
      .scrollPosition($position)
      .scrollTargetBehavior(PresentSnapping())
      .onScrollGeometryChange(for: CGFloat.self, of: \.contentOffset.y) { _, offset in
        // Laying out the scroll view also reports offsets, which mean nothing.
        guard isMoving else { return }
        clock.shift = RulerScale.shift(at: offset)
      }
      .onScrollPhaseChange { _, phase in
        isMoving = phase.isScrolling
        if !phase.isScrolling {
          clock.settle()
        }
        onUse(phase.isScrolling)
      }
      .background {
        RulerMarks(skyDate: skyDate)
      }
    }
    .overlay {
      Capsule()
        .fill(.white)
        .frame(height: 3)
        .padding(.horizontal, 6)
        .allowsHitTesting(false)
    }
    // As wide as the toolbar button above it.
    .frame(width: 44)
    .frame(maxHeight: 380)
    .clipShape(.capsule)
    .glassEffect(.regular.interactive(), in: .capsule)
    .accessibilityElement()
    .accessibilityLabel("Time of the Sky")
    .accessibilityValue(skyDate.formatted(.dateTime.weekday(.wide).hour().minute()))
    .accessibilityAdjustableAction { direction in
      switch direction {
      case .increment: move(to: clock.shift + 1_800)
      case .decrement: move(to: clock.shift - 1_800)
      @unknown default: break
      }
    }
    .accessibilityIdentifier("light.time")
  }

  private func returnToNow() {
    move(to: 0)
  }

  private func move(to shift: TimeInterval) {
    withAnimation(.smooth(duration: 1)) {
      position.scrollTo(y: RulerScale.offset(for: shift))
    }
  }
}

extension VerticalAlignment {

  private enum ShownTime: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> CGFloat {
      context[VerticalAlignment.center]
    }
  }

  /// Keeps the label beside the line, whether or not there is a button below.
  fileprivate static let shownTime = VerticalAlignment(ShownTime.self)
}

/// How the ruler's length stands for time. Later is lower, as in a calendar.
nonisolated enum RulerScale {

  static let pointsPerHour: CGFloat = 48

  /// The scrollable length, from the earliest to the latest shift.
  static let length = CGFloat(2 * SkyClock.reach / 3_600) * pointsPerHour

  static func offset(for shift: TimeInterval) -> CGFloat {
    CGFloat((shift + SkyClock.reach) / 3_600) * pointsPerHour
  }

  static func shift(at offset: CGFloat) -> TimeInterval {
    let shift = TimeInterval(offset / pointsPerHour) * 3_600 - SkyClock.reach
    return min(max(shift, -SkyClock.reach), SkyClock.reach)
  }
}

/// Lets the ruler come to rest on the present when it stops close to it.
private struct PresentSnapping: ScrollTargetBehavior {

  func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
    let present = RulerScale.offset(for: 0)
    if abs(target.rect.minY - present) < RulerScale.pointsPerHour / 6 {
      target.rect.origin.y = present
    }
  }
}

/// The marks of the ruler around `skyDate`, one for each quarter of an hour.
private struct RulerMarks: View {

  let skyDate: Date

  @Environment(\.calendar) private var calendar

  var body: some View {
    Canvas { context, size in
      let secondsPerPoint = 3_600 / Double(RulerScale.pointsPerHour)
      let reach = Double(size.height / 2) * secondsPerPoint
      let quarter = 900.0
      // Every time zone is offset from UTC by whole quarters of an hour.
      var time = ((skyDate.timeIntervalSince1970 - reach) / quarter).rounded(.up) * quarter

      while time <= skyDate.timeIntervalSince1970 + reach {
        let date = Date(timeIntervalSince1970: time)
        let y = size.height / 2 + (time - skyDate.timeIntervalSince1970) / secondsPerPoint
        // Fades toward both ends, where the hours come from and go to.
        let opacity = min(1, 3 * (1 - abs(2 * y / size.height - 1)))
        let time24 = calendar.dateComponents([.hour, .minute], from: date)
        let isHour = time24.minute == 0

        if isHour, let hour = time24.hour, hour.isMultiple(of: 3) {
          context.draw(
            Text(date, format: .dateTime.hour())
              .font(.system(size: 11, weight: .medium))
              .foregroundStyle(.white.opacity(opacity)),
            at: CGPoint(x: size.width / 2, y: y)
          )
        } else {
          let width: CGFloat = isHour ? 16 : 8
          context.fill(
            Path(
              roundedRect: CGRect(x: (size.width - width) / 2, y: y - 0.75, width: width, height: 1.5),
              cornerRadius: 0.75
            ),
            with: .color(.white.opacity((isHour ? 0.8 : 0.4) * opacity))
          )
        }
        time += quarter
      }
    }
  }
}

/// The time the light shows, with its day when that is not today.
private struct TimeLabel: View {

  let skyDate: Date
  let present: Date

  @Environment(\.calendar) private var calendar

  var body: some View {
    HStack(spacing: 6) {
      if let day {
        Text(day)
          .foregroundStyle(.secondary)
      }
      Text(skyDate, format: .dateTime.hour().minute())
        .monospacedDigit()
    }
    .font(.headline)
    .lineLimit(1)
    .padding(.horizontal, 16)
    .frame(minHeight: 44)
    .glassEffect(.regular, in: .capsule)
    // The ruler already speaks the time.
    .accessibilityHidden(true)
  }

  private var day: LocalizedStringResource? {
    if calendar.isDate(skyDate, inSameDayAs: present) {
      nil
    } else if skyDate < present {
      "Yesterday"
    } else {
      "Tomorrow"
    }
  }
}

#Preview {
  ZStack(alignment: .trailing) {
    LinearGradient(colors: [.purple, .orange], startPoint: .top, endPoint: .bottom)
      .ignoresSafeArea()
    TimeRuler(clock: SkyClock()) { _ in }
      .padding(16)
  }
  .preferredColorScheme(.dark)
}
