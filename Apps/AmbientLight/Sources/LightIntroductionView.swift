import BackdropBlur
import GaussianLinearGradient
import SwiftUI

/// Where the first launch stands.
enum LightIntroductionStep {
  /// The last day of the sky passes, down to the present.
  case passing(DayPassage)
  /// The words explain the light, before the system asks for location.
  case words
  /// The light is on its own, with how to reach the controls.
  case hint
}

/// The first launch, layered directly over the live light.
struct LightIntroductionView: View {

  let step: LightIntroductionStep
  let clock: SkyClock
  let onArrive: @MainActor @Sendable () -> Void
  let onSkip: @MainActor @Sendable () -> Void
  let onContinue: @MainActor @Sendable () -> Void
  let onShowControls: @MainActor @Sendable () -> Void
  let onLeaveHint: @MainActor @Sendable () -> Void

  var body: some View {
    ZStack(alignment: .bottom) {
      switch step {
      case .passing(let passage):
        PassingDay(passage: passage, onArrive: onArrive, onSkip: onSkip)
          .transition(.opacity)
      case .words:
        IntroductionWords(clock: clock, onContinue: onContinue)
          .transition(.opacity)
      case .hint:
        ControlsHint(onShowControls: onShowControls, onLeave: onLeaveHint)
          .transition(.opacity)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
  }
}

/// The time of the passing sky. A tap anywhere goes straight to the present.
private struct PassingDay: View {

  let passage: DayPassage
  let onArrive: @MainActor @Sendable () -> Void
  let onSkip: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: onSkip) {
      TimelineView(.animation(minimumInterval: 1.0 / 15)) { context in
        let date = passage.readableDate(at: context.date)
        IntroductionHeadline(
          caption: Text(date, format: .dateTime.day().month().year()),
          title: Text(date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute()),
          titleScale: 1.8
        )
      }
      .introductionColumn()
      .background { TextShade() }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Skip")
    .task {
      do {
        try await Task.sleep(for: .seconds(DayPassage.duration))
        onArrive()
      } catch {
        // Cancelled by the tap that skips the rest of the day.
      }
    }
  }
}

/// The label of the light, before the system asks for the location and says why.
/// Scrolls when it does not fit.
private struct IntroductionWords: View {

  let clock: SkyClock
  let onContinue: @MainActor @Sendable () -> Void

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        // The passing time comes to rest as the name of the work.
        TimelineView(.everyMinute) { _ in
          let date = clock.skyDate()
          IntroductionHeadline(
            caption: Text(date, format: .dateTime.day().month().year()),
            title: Text("Your Sky,\n\(date, format: .dateTime.hour().minute())")
          )
        }

        Text("Light, changing with the sun and moon.\nSeen from where you are.")
          .font(.body)
          .opacity(0.85)
          .fixedSize(horizontal: false, vertical: true)

        Button(action: onContinue) {
          Image(systemName: "arrow.right")
            .font(.title2.weight(.medium))
            .padding(8)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .accessibilityLabel("Continue")
        .padding(.top, 8)
      }
      .introductionColumn()
      .background { TextShade() }
    }
    .scrollBounceBehavior(.basedOnSize)
    .defaultScrollAnchor(.bottom, for: .alignment)
  }
}

/// Set like the label of an exhibition: a quiet line, then a large heavy one.
private struct IntroductionHeadline: View {

  let caption: Text
  let title: Text
  var titleScale = 1.0

  @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 46

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      caption
        .font(.subheadline.weight(.medium))
      title
        // Larger than this, a word or the time would not fit the width of an iPhone.
        .font(.system(size: min(titleSize, 68) * titleScale, weight: .bold))
        .tracking(-1 * titleScale)
    }
    .monospacedDigit()
    .fixedSize(horizontal: false, vertical: true)
  }
}

extension View {

  /// The left-aligned white text of the introduction, at one place in all steps.
  fileprivate func introductionColumn() -> some View {
    foregroundStyle(.white)
      .padding(24)
      .frame(maxWidth: 560, alignment: .leading)
      .frame(maxWidth: .infinity)
  }
}

/// How to reach the controls. Leaves on its own, so that only the light stays.
private struct ControlsHint: View {

  let onShowControls: @MainActor @Sendable () -> Void
  let onLeave: @MainActor @Sendable () -> Void

  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled

  var body: some View {
    Button(action: onShowControls) {
      Text("Tap for brightness and timer")
        .font(.subheadline.weight(.medium))
        .introductionColumn()
        .background { TextShade() }
    }
    .buttonStyle(.plain)
    // The scene is inactive while the system asks for location, so the time to
    // read the hint starts once that is answered.
    .task(id: scenePhase) {
      guard scenePhase == .active, !isVoiceOverEnabled else { return }
      do {
        try await Task.sleep(for: .seconds(12))
        onLeave()
      } catch {
        // Cancelled by a tap, or by the location prompt appearing.
      }
    }
  }
}

/// Blurs and darkens the light behind text of any height, fading out above it,
/// so that white text stays readable on a bright sky.
private struct TextShade: View {

  var fadeHeight = 200.0

  var body: some View {
    VStack(spacing: 0) {
      GaussianLinearGradient(
        colors: [.clear, .black.opacity(0.55)],
        startPoint: .top,
        endPoint: .bottom
      )
      .frame(height: fadeHeight)

      GaussianLinearGradient(
        colors: [.black.opacity(0.55), .black.opacity(0.72)],
        startPoint: .top,
        endPoint: .bottom
      )
    }
    .background {
      // The light is soft already, so a small radius would not show. This one
      // dissolves the border between its colors.
      VariableBlurView(
        maxBlurRadius: 60,
        configuration: .init(direction: .blurredBottomClearTop)
      )
    }
    .padding(.top, -fadeHeight)
    // Past the safe area, which scrolled content does not reach by itself.
    .padding(.bottom, -100)
    .allowsHitTesting(false)
  }
}

#Preview("Words") {
  LightIntroductionView(
    step: .words,
    clock: SkyClock(),
    onArrive: {},
    onSkip: {},
    onContinue: {},
    onShowControls: {},
    onLeaveHint: {}
  )
  .background(.orange)
}
