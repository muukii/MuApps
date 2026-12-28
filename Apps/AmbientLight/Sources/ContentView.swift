import SwiftUI

struct ContentView: View {

  @AppStorage("hasSeenLightIntroduction") private var hasSeenLightIntroduction =
    false
  @AppStorage(SkyLightForm.storageKey) private var lightForm = SkyLightForm.edge
  @AppStorage(SkyLightFrame.storageKey) private var lightFrame = SkyLightFrame.fullScreen
  #if DEBUG
  @AppStorage(SkyLightMotion.storageKey) private var lightMotion = SkyLightMotion.ripples
  #else
  private let lightMotion = SkyLightMotion.ripples
  #endif

  @Environment(AppContainer.self) private var appContainer
  @Environment(\.scenePhase) private var scenePhase

  /// The toolbar only leads to the settings, so it leaves the light by itself.
  @State private var isToolbarVisible = false
  @State private var isSettingsPresented = false
  @State private var lightTimer = LightTimer()
  @State private var toolbarHideTask: Task<Void, Never>?
  @State private var isLightRisen = false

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
            motion: lightMotion,
            coordinate: observerLocation.coordinate,
            display: display,
            isActive: !lightTimer.isExpired && scenePhase == .active
          )
          .opacity(isLightRisen ? 1 : 0)
          .contentShape(Rectangle())
          .gesture(
            TapGesture().onEnded {
              if isSettingsPresented {
                isSettingsPresented = false
              } else if isToolbarVisible {
                hideToolbar()
              } else {
                revealToolbar()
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
              revealToolbar()
            }
            .transition(.opacity.combined(with: .blurReplace))
          }
        }
        .toolbar {
          ToolbarItem(placement: .topBarTrailing) {
            Button("Settings", systemImage: "slider.horizontal.3") {
              hideToolbar()
              isSettingsPresented = true
            }
            .accessibilityIdentifier("light.settings")
          }
        }
        .toolbarVisibility(isToolbarVisible ? .visible : .hidden, for: .navigationBar)
      }
      .sheet(isPresented: $isSettingsPresented) {
        LightControls(
          form: $lightForm,
          lightFrame: $lightFrame,
          coordinate: observerLocation.coordinate,
          display: display,
          timer: lightTimer,
          screenBrightness: appContainer.screenBrightness,
          isLocationDenied: observerLocation.isDenied,
          isLocationEstimated: observerLocation.isEstimated
        )
      }
    }
    // The light reaches the edges, so the Home indicator would stay on top of it.
    .persistentSystemOverlays(isToolbarVisible || isSettingsPresented ? .automatic : .hidden)
    .animation(.smooth, value: hasSeenLightIntroduction)
    .animation(.smooth, value: isToolbarVisible)
    .animation(.smooth(duration: 0.8), value: lightTimer.isExpired)
    .onChange(of: lightTimer.isExpired, initial: true) { _, isExpired in
      appContainer.setLightEmissionActive(!isExpired)
      if isExpired {
        hideToolbar()
        isSettingsPresented = false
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
        revealToolbar()
      }
    }
    .onDisappear {
      toolbarHideTask?.cancel()
    }
  }

  private func hideToolbar() {
    toolbarHideTask?.cancel()
    isToolbarVisible = false
  }

  private func revealToolbar() {
    guard hasSeenLightIntroduction, !lightTimer.isExpired else { return }

    isToolbarVisible = true
    toolbarHideTask?.cancel()
    toolbarHideTask = Task {
      do {
        try await Task.sleep(for: .seconds(6))
        isToolbarVisible = false
      } catch {
        // Cancellation is expected whenever the toolbar is hidden or shown again.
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
