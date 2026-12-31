import SwiftUI

/// What lies over the light.
private enum TVScreen {
  /// The first launch plays the last day of the sky.
  case passingDay(DayPassage)
  /// The words explain the light, before the system asks for location.
  case words
  /// Nothing but the light, at first with how to reach the controls.
  case light(showsHint: Bool)
  case controls

  enum ID {
    case passingDay
    case words
    case light
    case controls
  }

  var id: ID {
    switch self {
    case .passingDay: .passingDay
    case .words: .words
    case .light: .light
    case .controls: .controls
    }
  }
}

struct TVContentView: View {

  let observerLocation: ObserverLocation

  @AppStorage("hasSeenLightIntroduction") private var hasSeenLightIntroduction = false
  @AppStorage(SkyLightForm.storageKey) private var lightForm = SkyLightForm.edge
  @AppStorage(SkyLightFrame.storageKey) private var lightFrame = SkyLightFrame.fullScreen

  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reducesMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled

  @State private var screen = TVScreen.light(showsHint: false)
  @State private var isShowingSettings = false
  /// The day the first launch plays. It stays after it has passed, since taking
  /// it away replaces the light, which would show.
  @State private var dayPassage: DayPassage?
  @State private var isLightRisen = false
  @State private var clock = SkyClock()
  @State private var timer = LightTimer()
  @State private var hideTask: Task<Void, Never>?

  private var isIntroducing: Bool {
    switch screen {
    case .passingDay, .words, .light(showsHint: true): true
    case .light(showsHint: false), .controls: false
    }
  }

  var body: some View {
    GeometryReader { geometry in
      ZStack {
        SkyLightView(
          form: lightForm,
          lightFrame: lightFrame,
          clock: clock,
          coordinate: observerLocation.coordinate,
          display: LightDisplay(geometry),
          isActive: !timer.isExpired && scenePhase != .background,
          passage: dayPassage,
          headroomShare: isIntroducing ? 0 : 1
        )
        .opacity(isLightRisen ? 1 : 0)

        if timer.isExpired {
          TVRestView(onWake: timer.wake)
            .transition(.opacity)
        } else {
          overlay
            .transition(.opacity)
        }
      }
    }
    .animation(.smooth, value: screen.id)
    .animation(.smooth(duration: 0.8), value: timer.isExpired)
    .fullScreenCover(isPresented: $isShowingSettings) {
      TVSettingsView(
        skyDate: clock.settledSkyDate(),
        coordinate: observerLocation.coordinate,
        isLocationDenied: observerLocation.isDenied,
        isLocationEstimated: observerLocation.isEstimated
      )
    }
    .onChange(of: isShowingSettings) { keepControls() }
    .onChange(of: keepsAwake, initial: true) { _, keepsAwake in
      UIApplication.shared.isIdleTimerDisabled = keepsAwake
    }
    .onChange(of: timer.isExpired) { _, isExpired in
      guard isExpired else { return }
      isShowingSettings = false
      show(.light(showsHint: false))
    }
    .onChange(of: observerLocation.coordinate, initial: true) { _, coordinate in
      clock.coordinate = coordinate
    }
    .onChange(of: scenePhase, initial: true) { _, phase in
      guard phase == .active else { return }
      timer.reconcile()
      // The introduction explains the light before the system asks for location.
      if hasSeenLightIntroduction {
        observerLocation.update()
      }
    }
    .onAppear(perform: begin)
  }

  /// Whether the screen saver and sleep have to wait for the light.
  private var keepsAwake: Bool { scenePhase == .active && !timer.isExpired }

  @ViewBuilder
  private var overlay: some View {
    switch screen {
    case .passingDay(let passage):
      TVPassingDay(
        passage: passage,
        onArrive: {
          // Like the hint, the day runs on while it fades out after a skip.
          guard case .passingDay = screen else { return }
          show(.words)
        },
        onSkip: {
          dayPassage = nil
          show(.words)
        }
      )
    case .words:
      TVIntroductionWords(clock: clock) {
        hasSeenLightIntroduction = true
        observerLocation.update()
        show(.light(showsHint: true))
      }
    case .light(let showsHint):
      TVBareLight(
        showsHint: showsHint,
        onUse: { show(.controls) },
        onLeaveHint: {
          // The time of the hint runs on while it fades out behind the controls.
          guard case .light = screen else { return }
          withAnimation(.smooth(duration: 1.2)) {
            show(.light(showsHint: false))
          }
        }
      )
    case .controls:
      TVControls(
        form: $lightForm,
        lightFrame: $lightFrame,
        clock: clock,
        timer: timer,
        onUse: { keepControls(isMoving: $0) },
        onOpenSettings: { isShowingSettings = true }
      )
      .onExitCommand { show(.light(showsHint: false)) }
    }
  }

  private func begin() {
    withAnimation(.smooth(duration: 3)) {
      isLightRisen = true
    }
    if hasSeenLightIntroduction {
      show(.controls)
    } else if reducesMotion || isVoiceOverEnabled {
      show(.words)
    } else {
      let passage = DayPassage(
        coordinate: observerLocation.coordinate,
        start: .now,
        arrival: clock.present(at: .now + DayPassage.duration)
      )
      dayPassage = passage
      show(.passingDay(passage))
    }
  }

  private func show(_ screen: TVScreen) {
    self.screen = screen
    keepControls()
  }

  /// Starts the time anew after which unused controls leave the light alone. It does
  /// not run while the ruler moves, which reports its rest.
  private func keepControls(isMoving: Bool = false) {
    hideTask?.cancel()
    // VoiceOver takes longer to read the controls than they would stay.
    guard case .controls = screen, !isMoving, !isShowingSettings, !isVoiceOverEnabled else {
      return
    }
    hideTask = Task {
      do {
        try await Task.sleep(for: .seconds(10))
        show(.light(showsHint: false))
      } catch {
        // Cancelled by the next use of the controls.
      }
    }
  }
}

/// The light on its own. Any use of the remote brings up the controls, except
/// Back, which the system takes to leave the app.
private struct TVBareLight: View {

  let showsHint: Bool
  let onUse: @MainActor @Sendable () -> Void
  let onLeaveHint: @MainActor @Sendable () -> Void

  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled

  var body: some View {
    TVWholeScreenButton(title: "Show Controls", action: onUse) {
      if showsHint {
        Text("Click the remote for time and timer")
          .font(.headline)
          .foregroundStyle(.white)
          .tvIntroductionColumn()
          .transition(.opacity)
      }
    }
    .onMoveCommand { _ in onUse() }
    .onPlayPauseCommand(perform: onUse)
    // The location prompt covers the hint at first, which must not take from its time.
    .task(id: scenePhase) {
      guard showsHint, scenePhase == .active, !isVoiceOverEnabled else { return }
      do {
        try await Task.sleep(for: .seconds(12))
        onLeaveHint()
      } catch {
        // The controls came up first, or the prompt did.
      }
    }
  }
}

/// The dark screen after the timer.
///
/// Its words leave by themselves, since even dim ones light up a dark room from a
/// large display. They come back with the app, which would look broken all in black.
/// Only a click or Play/Pause wakes the light: a remote that is brushed against in bed
/// reports a swipe.
private struct TVRestView: View {

  let onWake: @MainActor @Sendable () -> Void

  @Environment(\.scenePhase) private var scenePhase
  @State private var areWordsVisible = true

  var body: some View {
    TVWholeScreenButton(title: "Light off", action: onWake) {
      VStack(spacing: 24) {
        Image(systemName: "moon.zzz")
          .font(.system(size: 76, weight: .light))
        Text("Light off")
          .font(.title3.weight(.semibold))
        Text("Click to wake")
          .font(.callout)
      }
      .foregroundStyle(.white.opacity(0.48))
      .opacity(areWordsVisible ? 1 : 0)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .background(.black, ignoresSafeAreaEdges: .all)
    .onPlayPauseCommand(perform: onWake)
    .animation(.smooth(duration: 3), value: areWordsVisible)
    .task(id: scenePhase) {
      guard scenePhase == .active else { return }
      areWordsVisible = true
      do {
        try await Task.sleep(for: .seconds(8))
        areWordsVisible = false
      } catch {
        // The light was woken first, or the app was left.
      }
    }
  }
}

/// Takes the clicks of the remote for the whole screen, without the lift and the
/// platter that a focused button has.
struct TVWholeScreenButton<Label: View>: View {

  let title: LocalizedStringKey
  let action: @MainActor @Sendable () -> Void
  @ViewBuilder let label: Label

  var body: some View {
    Button(action: action) {
      ZStack(alignment: .bottomLeading) {
        // A label can be empty, and a button without a size cannot have the focus,
        // which would leave the remote without effect.
        Color.clear
        label
      }
      .contentShape(.rect)
    }
    .buttonStyle(UndecoratedButtonStyle())
    .accessibilityLabel(title)
  }
}

private struct UndecoratedButtonStyle: ButtonStyle {

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
  }
}
