import SwiftUI

struct ContentView: View {

  @AppStorage("hasSeenLightIntroduction") private var hasSeenLightIntroduction =
    false

  @Environment(AppContainer.self) private var appContainer
  @Environment(\.scenePhase) private var scenePhase

  @State private var isInterfaceVisible = false
  @State private var isTimerPresented = false
  @State private var isAboutPresented = false
  @State private var lightTimer = LightTimer()
  @State private var interfaceHideTask: Task<Void, Never>?
  @State private var isLightRisen = false

  private let interfaceHideDelay: Duration = .seconds(6)

  private var observerLocation: ObserverLocation { appContainer.observerLocation }

  var body: some View {
    ZStack {
      Color.black
        .ignoresSafeArea()

      SkyLightView(
        coordinate: observerLocation.coordinate,
        isActive: !lightTimer.isExpired && scenePhase == .active
      )
      .opacity(isLightRisen ? 1 : 0)
      .contentShape(Rectangle())
      .gesture(
        TapGesture().onEnded(revealInterface),
        isEnabled: hasSeenLightIntroduction
          && !lightTimer.isExpired
          && !isInterfaceVisible
      )
      .allowsHitTesting(!lightTimer.isExpired)

      if lightTimer.isExpired {
        LightRestView(onWake: lightTimer.wake)
          .transition(.opacity)
      } else if !hasSeenLightIntroduction {
        LightIntroductionView {
          hasSeenLightIntroduction = true
          observerLocation.update()
          revealInterface()
        }
        .transition(.opacity.combined(with: .blurReplace))
      } else if isInterfaceVisible {
        LightInterfaceOverlay(
          coordinate: observerLocation.coordinate,
          isTimerRunning: lightTimer.isRunning,
          screenBrightness: appContainer.screenBrightness,
          onAdjustBrightness: adjustBrightness(isEditing:),
          onOpenTimer: openTimer,
          onOpenAbout: openAbout,
          onDismissInterface: hideInterface
        )
        .transition(.blurReplace.animation(.smooth))
      }
    }
    .animation(.smooth, value: hasSeenLightIntroduction)
    .animation(.smooth, value: isInterfaceVisible)
    .animation(.smooth(duration: 0.8), value: lightTimer.isExpired)
    .sheet(isPresented: $isTimerPresented, onDismiss: revealInterface) {
      LightTimerView(timer: lightTimer)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
    .sheet(isPresented: $isAboutPresented, onDismiss: revealInterface) {
      LightAboutView(isLocationDenied: observerLocation.isDenied)
    }
    .onChange(of: lightTimer.isExpired, initial: true) { _, isExpired in
      appContainer.setLightEmissionActive(!isExpired)
      if isExpired {
        interfaceHideTask?.cancel()
        isInterfaceVisible = false
        isTimerPresented = false
        isAboutPresented = false
      }
    }
    .onChange(of: scenePhase, initial: true) { _, newPhase in
      guard newPhase == .active else { return }
      lightTimer.reconcile()
      // The introduction explains the light before the system asks for location.
      if hasSeenLightIntroduction {
        observerLocation.update()
      }
    }
    .onAppear {
      appContainer.setScenePhase(scenePhase)
      withAnimation(.smooth(duration: 3)) {
        isLightRisen = true
      }
      if hasSeenLightIntroduction {
        revealInterface()
      }
    }
    .onDisappear {
      interfaceHideTask?.cancel()
    }
  }

  private func openTimer() {
    interfaceHideTask?.cancel()
    isTimerPresented = true
  }

  private func openAbout() {
    interfaceHideTask?.cancel()
    isAboutPresented = true
  }

  private func adjustBrightness(isEditing: Bool) {
    if isEditing {
      interfaceHideTask?.cancel()
    } else {
      scheduleInterfaceHide()
    }
  }

  private func hideInterface() {
    interfaceHideTask?.cancel()
    isInterfaceVisible = false
  }

  private func revealInterface() {
    guard hasSeenLightIntroduction, !lightTimer.isExpired else { return }

    isInterfaceVisible = true
    scheduleInterfaceHide()
  }

  private func scheduleInterfaceHide() {
    interfaceHideTask?.cancel()
    interfaceHideTask = Task {
      do {
        try await Task.sleep(for: interfaceHideDelay)
        guard !Task.isCancelled, !isTimerPresented, !isAboutPresented else { return }
        isInterfaceVisible = false
      } catch {
        // Cancellation is expected whenever the interface is used again.
      }
    }
  }
}

/// The transient top label and bottom controls shown over the light canvas.
private struct LightInterfaceOverlay: View {

  let coordinate: GeographicCoordinate
  let isTimerRunning: Bool
  let screenBrightness: ScreenBrightness
  let onAdjustBrightness: @MainActor @Sendable (_ isEditing: Bool) -> Void
  let onOpenTimer: @MainActor @Sendable () -> Void
  let onOpenAbout: @MainActor @Sendable () -> Void
  let onDismissInterface: @MainActor @Sendable () -> Void

  var body: some View {
    ZStack {
      LightInterfaceLegibilityLayer()

      VStack(alignment: .leading, spacing: 0) {
        HStack(alignment: .top, spacing: 16) {
          SkyIdentityView(sky: SkyEphemeris(date: SkyClock().skyDate(), coordinate: coordinate))
            .allowsHitTesting(false)

          Spacer(minLength: 0)

          Button("About Calm Light", systemImage: "info.circle", action: onOpenAbout)
            .labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: 44)
            .buttonStyle(.glass)
        }

        // Only the empty canvas dismisses the interface. Keeping this gesture
        // out of the control region prevents a dock button tap from also
        // triggering the background dismissal recognizer.
        Color.clear
          .contentShape(Rectangle())
          .onTapGesture(perform: onDismissInterface)
          .frame(minHeight: 24)

        HStack(spacing: 12) {
          ScreenBrightnessControl(
            screenBrightness: screenBrightness,
            onEditingChanged: onAdjustBrightness
          )

          TimerButton(isTimerRunning: isTimerRunning, action: onOpenTimer)
        }
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity)
      }
      .safeAreaPadding(.horizontal, 20)
      .safeAreaPadding(.vertical, 18)
      .frame(maxWidth: 720)
      .frame(maxWidth: .infinity)
    }
  }
}

/// Darkens only the interface edges, leaving the center of the light untouched.
private struct LightInterfaceLegibilityLayer: View {

  var body: some View {
    VStack(spacing: 0) {
      LinearGradient(
        colors: [.black.opacity(0.52), .black.opacity(0)],
        startPoint: .top,
        endPoint: .bottom
      )
      .frame(height: 180)

      Spacer(minLength: 0)

      LinearGradient(
        colors: [.black.opacity(0), .black.opacity(0.52)],
        startPoint: .top,
        endPoint: .bottom
      )
      .frame(height: 190)
    }
    .ignoresSafeArea()
    .allowsHitTesting(false)
  }
}

/// The part of the day on display and where its light stands in the sky.
private struct SkyIdentityView: View {

  let sky: SkyEphemeris

  var body: some View {
    let moment = SkyMoment(sky: sky)

    VStack(alignment: .leading, spacing: 4) {
      Text(moment.title)
        .font(.system(.title2, design: .serif, weight: .medium))
        .foregroundStyle(Color(red: 0.97, green: 0.96, blue: 0.93))

      Text(moment.summary(sky: sky))
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.7))
    }
    .shadow(color: .black.opacity(0.55), radius: 12, y: 2)
  }
}

/// The device's screen brightness, adjustable without leaving the light.
private struct ScreenBrightnessControl: View {

  let screenBrightness: ScreenBrightness
  let onEditingChanged: @MainActor @Sendable (_ isEditing: Bool) -> Void

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "sun.min")
        .accessibilityHidden(true)

      Slider(
        value: Binding(
          get: { screenBrightness.level },
          set: { screenBrightness.setLevel($0) }
        ),
        in: 0...1,
        onEditingChanged: onEditingChanged
      )
      .accessibilityLabel("Screen Brightness")
      .accessibilityIdentifier("light.screenBrightness")

      Image(systemName: "sun.max")
        .accessibilityHidden(true)
    }
    .font(.body.weight(.medium))
    .foregroundStyle(.white)
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
    .glassEffect(.regular.interactive(), in: .capsule)
  }
}

/// Opens the light timer, and shows whether one is running.
private struct TimerButton: View {

  let isTimerRunning: Bool
  let action: @MainActor @Sendable () -> Void

  var body: some View {
    Button("Timer", systemImage: isTimerRunning ? "timer.circle.fill" : "timer", action: action)
      .labelStyle(.iconOnly)
      .font(.title3.weight(.medium))
      .foregroundStyle(isTimerRunning ? Color.orange : .white)
      .frame(width: 48, height: 48)
      .contentShape(Circle())
      .glassEffect(.regular.interactive(), in: .circle)
  }
}

/// First-run product introduction layered directly over the live light.
private struct LightIntroductionView: View {

  let onBegin: @MainActor @Sendable () -> Void

  var body: some View {
    ScrollView {
      LightIntroductionContent(onBegin: onBegin)
        .padding(26)
        .frame(maxWidth: 560, alignment: .leading)
        .frame(maxWidth: .infinity)
    }
    .scrollBounceBehavior(.basedOnSize)
    .defaultScrollAnchor(.bottom, for: .alignment)
    .safeAreaPadding(.bottom, 12)
    .background {
      LinearGradient(
        stops: [
          .init(color: .black.opacity(0.08), location: 0),
          .init(color: .black.opacity(0.22), location: 0.45),
          .init(color: .black.opacity(0.92), location: 1),
        ],
        startPoint: .top,
        endPoint: .bottom
      )
      .ignoresSafeArea()
    }
  }
}

/// Introduction content that can scroll when the window or text size requires it.
private struct LightIntroductionContent: View {

  let onBegin: @MainActor @Sendable () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 24) {
      VStack(alignment: .leading, spacing: 10) {
        Text("CALM LIGHT")
          .font(.caption.weight(.semibold))
          .tracking(2.4)
          .foregroundStyle(.white.opacity(0.68))

        Text("Set down your screen.\nLet it glow.")
          .font(.system(.largeTitle, design: .serif, weight: .medium))
          .foregroundStyle(Color(red: 0.97, green: 0.96, blue: 0.93))
          .fixedSize(horizontal: false, vertical: true)

        Text(
          "The sun and moon as they stand above you now, floating in the dark. Calm Light uses your approximate location to place them."
        )
        .font(.body)
        .foregroundStyle(.white.opacity(0.72))
        .fixedSize(horizontal: false, vertical: true)
      }

      IntroductionFeatureStrip()

      Button(action: onBegin) {
        Text("Begin")
          .font(.headline)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 6)
      }
      .buttonStyle(.glassProminent)
      .controlSize(.large)
    }
  }
}

/// What the light offers, introduced before the live controls appear.
private struct IntroductionFeatureStrip: View {

  var body: some View {
    ViewThatFits {
      HStack(spacing: 20) {
        IntroductionFeature(title: "Sun", systemImage: "sun.max")
        IntroductionFeature(title: "Moon", systemImage: "moon")
        IntroductionFeature(title: "Timer", systemImage: "timer")
      }

      VStack(alignment: .leading, spacing: 12) {
        IntroductionFeature(title: "Sun", systemImage: "sun.max")
        IntroductionFeature(title: "Moon", systemImage: "moon")
        IntroductionFeature(title: "Timer", systemImage: "timer")
      }
    }
  }
}

/// A single concise capability in the first-run feature strip.
private struct IntroductionFeature: View {

  let title: LocalizedStringResource
  let systemImage: String

  var body: some View {
    Label(title, systemImage: systemImage)
      .font(.subheadline.weight(.medium))
      .foregroundStyle(.white.opacity(0.82))
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Timer configuration and current countdown.
private struct LightTimerView: View {

  let timer: LightTimer

  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: 26) {
          TimerStatusView(endDate: timer.endDate)

          TimerPresetButtons { preset in
            timer.start(preset)
            dismiss()
          }

          if timer.isRunning {
            Button("Stop Timer", role: .destructive) {
              timer.cancel()
              dismiss()
            }
          }

          Text("When time ends, the light turns off and the screen can sleep.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
      }
      .scrollBounceBehavior(.basedOnSize)
      .defaultScrollAnchor(.center, for: .alignment)
      .navigationTitle("Light Timer")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }
        }
      }
    }
  }
}

/// The fixed set of timer durations shown as equally sized choices.
private struct TimerPresetButtons: View {

  let onSelect: @MainActor @Sendable (LightTimer.Preset) -> Void

  var body: some View {
    HStack(spacing: 10) {
      ForEach(LightTimer.Preset.allCases) { preset in
        Button {
          onSelect(preset)
        } label: {
          Text(preset.title)
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 42)
        }
        .buttonStyle(.glass)
      }
    }
  }
}

/// Timer icon and live countdown, isolated so only this region updates each second.
private struct TimerStatusView: View {

  let endDate: Date?

  var body: some View {
    VStack(spacing: 10) {
      Image(systemName: endDate == nil ? "moon.stars" : "timer.circle.fill")
        .font(.system(size: 40, weight: .light))
        .foregroundStyle(.tint)

      if let endDate {
        Text(endDate, style: .timer)
          .font(.system(.largeTitle, design: .monospaced, weight: .medium))
          .monospacedDigit()
      } else {
        Text("Let the light end on its own")
          .font(.title3.weight(.medium))
      }
    }
  }
}

/// Black resting state entered when the light timer reaches zero.
private struct LightRestView: View {

  let onWake: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: onWake) {
      VStack(spacing: 12) {
        Image(systemName: "moon.zzz")
          .font(.system(size: 34, weight: .light))

        Text("Light off")
          .font(.system(.title2, design: .serif, weight: .medium))

        Text("Tap to wake")
          .font(.footnote)
      }
      .foregroundStyle(.white.opacity(0.48))
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .background(.black)
  }
}

#Preview("First Launch") {
  ContentView()
    .environment(AppContainer())
}
