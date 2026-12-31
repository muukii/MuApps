import SwiftUI

/// The controls of the light, along the lower edge of the display.
///
/// The ruler of the hours comes first and has the focus, so a swipe to the side
/// moves the sky at once. The light changes behind the controls as they are used, so
/// there are no pictures to choose from.
struct TVControls: View {

  @Binding var form: SkyLightForm
  @Binding var lightFrame: SkyLightFrame
  let clock: SkyClock
  let timer: LightTimer
  /// Called on each use, to keep the controls for longer, with whether the ruler moves.
  let onUse: @MainActor @Sendable (_ isMoving: Bool) -> Void
  let onOpenSettings: @MainActor @Sendable () -> Void

  @FocusState private var focus: TVControlItem?

  var body: some View {
    VStack(spacing: 32) {
      TVTimeRuler(clock: clock, focus: $focus, onUse: onUse)

      HStack(spacing: 24) {
        timerItems

        Spacer(minLength: 0)

        LookButton(title: "Light", value: form.title) { form = form.next }
          .focused($focus, equals: .light)
        LookButton(title: "Frame", value: lightFrame.title) { lightFrame = lightFrame.next }
          .focused($focus, equals: .frame)

        Button("Settings", systemImage: "gearshape", action: onOpenSettings)
          .labelStyle(.iconOnly)
          .buttonBorderShape(.circle)
          .focused($focus, equals: .settings)
      }
      .buttonStyle(.glass)
      .focusSection()
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    .defaultFocus($focus, .ruler)
    .onChange(of: focus) { onUse(false) }
    .onChange(of: form) { onUse(false) }
    .onChange(of: lightFrame) { onUse(false) }
    .onChange(of: timer.endDate) { onUse(false) }
  }

  @ViewBuilder
  private var timerItems: some View {
    HStack(spacing: 16) {
      Image(systemName: "timer")
        .accessibilityHidden(true)
      if let endDate = timer.endDate {
        Text(endDate, style: .timer)
          .monospacedDigit()
      } else {
        Text("Timer")
      }
    }
    .font(.headline)
    .fixedSize()
    .padding(.horizontal, 28)
    .padding(.vertical, 16)
    // The bright side of the sky can lie right behind it.
    .glassEffect(.regular, in: .capsule)

    if timer.isRunning {
      Button("Stop Timer") {
        timer.cancel()
        focus = .preset(.fifteenMinutes)
      }
      .focused($focus, equals: .stopTimer)
    } else {
      ForEach(LightTimer.Preset.allCases) { preset in
        Button {
          timer.start(preset)
          focus = .stopTimer
        } label: {
          Text(preset.title)
        }
        .focused($focus, equals: .preset(preset))
      }
    }
  }
}

/// What the remote can go to.
enum TVControlItem: Hashable {
  case now
  case ruler
  case preset(LightTimer.Preset)
  case stopTimer
  case light
  case frame
  case settings
}

/// Names one side of the look and the option in use. A click goes on to the next.
private struct LookButton: View {

  let title: LocalizedStringResource
  let value: LocalizedStringResource
  let action: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Text(title)
          .opacity(0.8)
        Text(value)
          .fontWeight(.semibold)
          .contentTransition(.opacity)
      }
    }
    .animation(.smooth(duration: 0.3), value: value.key)
    .accessibilityLabel(Text(title))
    .accessibilityValue(Text(value))
  }
}

extension CaseIterable where Self: Equatable, AllCases: BidirectionalCollection {

  /// The option after this one, and the first one after the last.
  fileprivate var next: Self {
    let all = Self.allCases
    let next = all.index(after: all.firstIndex(of: self)!)
    return next == all.endIndex ? all.first! : all[next]
  }
}
