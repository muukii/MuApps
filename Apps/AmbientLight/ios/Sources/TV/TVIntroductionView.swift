import SwiftUI

/// The time of the passing sky. A click goes straight to the present.
struct TVPassingDay: View {

  let passage: DayPassage
  let onArrive: @MainActor @Sendable () -> Void
  let onSkip: @MainActor @Sendable () -> Void

  var body: some View {
    TVWholeScreenButton(title: "Skip", action: onSkip) {
      TimelineView(.animation(minimumInterval: 1.0 / 15)) { context in
        let date = passage.readableDate(at: context.date)
        TVHeadline(
          caption: Text(date, format: .dateTime.day().month().year()),
          title: Text(date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute()),
          titleSize: 160
        )
      }
      .tvIntroductionColumn()
    }
    .task {
      do {
        try await Task.sleep(for: .seconds(DayPassage.duration))
        onArrive()
      } catch {
        // Cancelled by the click that skips the rest of the day.
      }
    }
  }
}

/// The label of the light, before the system asks for the location and says why.
struct TVIntroductionWords: View {

  let clock: SkyClock
  let onContinue: @MainActor @Sendable () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 32) {
      // The passing time comes to rest as the name of the work.
      TimelineView(.everyMinute) { _ in
        let date = clock.skyDate()
        TVHeadline(
          caption: Text(date, format: .dateTime.day().month().year()),
          title: Text("Your Sky,\n\(date, format: .dateTime.hour().minute())"),
          titleSize: 96
        )
      }

      Text("Light, changing with the sun and moon.\nSeen from where you are.")
        .font(.body)
        .foregroundStyle(.white.opacity(0.85))

      Button("Continue", action: onContinue)
        .buttonStyle(.glass)
        .padding(.top, 16)
    }
    .tvIntroductionColumn()
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
  }
}

/// Set like the label of an exhibition: a quiet line, then a large heavy one.
private struct TVHeadline: View {

  let caption: Text
  let title: Text
  let titleSize: CGFloat

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      caption
        .font(.headline.weight(.medium))
      title
        .font(.system(size: titleSize, weight: .bold))
        .tracking(-titleSize / 46)
    }
    .monospacedDigit()
    .foregroundStyle(.white)
    .fixedSize()
  }
}

extension View {

  /// Text along the left edge, on a shade that keeps it readable on a bright sky.
  ///
  /// The text sets its own color: one set here would also reach a button, whose label
  /// has to turn dark while it has the focus.
  func tvIntroductionColumn() -> some View {
    frame(maxWidth: .infinity, alignment: .leading)
      .background(alignment: .bottom) {
        LinearGradient(
          stops: [
            .init(color: .clear, location: 0),
            // A straight start shows as a line across a bright sky.
            .init(color: .black.opacity(0.02), location: 0.08),
            .init(color: .black.opacity(0.07), location: 0.16),
            .init(color: .black.opacity(0.2), location: 0.3),
            .init(color: .black.opacity(0.55), location: 0.65),
            .init(color: .black.opacity(0.72), location: 1),
          ],
          startPoint: .top,
          endPoint: .bottom
        )
        .padding(.top, -320)
        .ignoresSafeArea()
      }
  }
}
