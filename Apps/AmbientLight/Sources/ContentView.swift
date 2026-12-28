import SwiftUI

struct ContentView: View {

  @AppStorage("hasSeenLightIntroduction") private var hasSeenLightIntroduction =
    false
  @AppStorage(SkyLightForm.storageKey) private var lightForm = SkyLightForm.edge
  @AppStorage(SkyLightFrame.storageKey) private var lightFrame = SkyLightFrame.fullScreen

  @Environment(AppContainer.self) private var appContainer
  @Environment(\.scenePhase) private var scenePhase

  /// The controls and the toolbar, which come and go together.
  @State private var isInterfaceVisible = false
  @State private var isSettingsPresented = false
  @State private var lightTimer = LightTimer()
  @State private var interfaceHideTask: Task<Void, Never>?
  @State private var isLightRisen = false
  @State private var clock = SkyClock()

  private var observerLocation: ObserverLocation { appContainer.observerLocation }

  var body: some View {
    // Read outside the stack, so the toolbar does not count as part of the display.
    GeometryReader { geometry in
      let display = LightDisplay(geometry)

      NavigationStack {
        ZStack {
          Color.black
            .ignoresSafeArea()

          SkyLightView(
            form: lightForm,
            lightFrame: lightFrame,
            clock: clock,
            coordinate: observerLocation.coordinate,
            display: display,
            isActive: !lightTimer.isExpired && scenePhase == .active
          )
          .opacity(isLightRisen ? 1 : 0)
          .contentShape(Rectangle())
          .gesture(
            TapGesture().onEnded {
              if isInterfaceVisible {
                hideInterface()
              } else {
                revealInterface()
              }
            },
            isEnabled: hasSeenLightIntroduction && !lightTimer.isExpired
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
          }

          if isInterfaceVisible {
            TimeRuler(clock: clock) { isMoving in
              scheduleInterfaceHide(after: isMoving ? nil : .seconds(6))
            }
            .padding(.trailing, 16)
            .padding(.top, 8)
            // Clears the raised sheet, or the low one where there is no more room.
            .padding(.bottom, display.size.height > display.size.width ? 290 : 100)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .transition(.opacity)
          }
        }
        .toolbar {
          ToolbarItem(placement: .topBarTrailing) {
            Button("Settings", systemImage: "gearshape") {
              isSettingsPresented = true
            }
            .accessibilityIdentifier("light.settings")
          }
        }
        .toolbarVisibility(isInterfaceVisible ? .visible : .hidden, for: .navigationBar)
      }
      .sheet(isPresented: $isInterfaceVisible, onDismiss: { interfaceHideTask?.cancel() }) {
        LightControls(
          form: $lightForm,
          lightFrame: $lightFrame,
          clock: clock,
          coordinate: observerLocation.coordinate,
          display: display,
          timer: lightTimer,
          screenBrightness: appContainer.screenBrightness,
          isLocationDenied: observerLocation.isDenied,
          isLocationEstimated: observerLocation.isEstimated,
          isSettingsPresented: $isSettingsPresented,
          onUse: scheduleInterfaceHide(after:)
        )
      }
    }
    // The light reaches the edges, so the Home indicator would stay on top of it.
    .persistentSystemOverlays(isInterfaceVisible ? .automatic : .hidden)
    .animation(.smooth, value: hasSeenLightIntroduction)
    .animation(.smooth, value: isInterfaceVisible)
    .animation(.smooth(duration: 0.8), value: lightTimer.isExpired)
    .onChange(of: lightTimer.isExpired, initial: true) { _, isExpired in
      appContainer.setLightEmissionActive(!isExpired)
      if isExpired {
        isSettingsPresented = false
        hideInterface()
      }
    }
    .onChange(of: observerLocation.coordinate, initial: true) { _, coordinate in
      clock.coordinate = coordinate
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

  private func hideInterface() {
    interfaceHideTask?.cancel()
    isInterfaceVisible = false
  }

  private func revealInterface() {
    guard hasSeenLightIntroduction, !lightTimer.isExpired else { return }

    isInterfaceVisible = true
    scheduleInterfaceHide(after: .seconds(6))
  }

  private func scheduleInterfaceHide(after stay: Duration?) {
    interfaceHideTask?.cancel()
    guard let stay else { return }
    interfaceHideTask = Task {
      do {
        try await Task.sleep(for: stay)
        guard !Task.isCancelled else { return }
        isInterfaceVisible = false
      } catch {
        // Cancellation is expected whenever the interface is used again.
      }
    }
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
          .font(.largeTitle.weight(.semibold))
          .foregroundStyle(Color(red: 0.97, green: 0.96, blue: 0.93))
          .fixedSize(horizontal: false, vertical: true)

        Text(
          "The light of the sky above you now, changing with the sun and the moon. Calm Light uses your approximate location to follow it."
        )
        .font(.body)
        .foregroundStyle(.white.opacity(0.72))
        .fixedSize(horizontal: false, vertical: true)
      }

      IntroductionFeatureStrip()

      Button(action: onBegin) {
        Text("Begin")
          .font(.headline)
          .foregroundStyle(.black)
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
        IntroductionFeature(title: "Daylight", systemImage: "sun.max")
        IntroductionFeature(title: "Moonlight", systemImage: "moon")
        IntroductionFeature(title: "Timer", systemImage: "timer")
      }

      VStack(alignment: .leading, spacing: 12) {
        IntroductionFeature(title: "Daylight", systemImage: "sun.max")
        IntroductionFeature(title: "Moonlight", systemImage: "moon")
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

/// Black resting state entered when the light timer reaches zero.
private struct LightRestView: View {

  let onWake: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: onWake) {
      VStack(spacing: 12) {
        Image(systemName: "moon.zzz")
          .font(.system(size: 34, weight: .light))

        Text("Light off")
          .font(.title2.weight(.semibold))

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
