import SwiftUI
import WidgetKit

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

  /// The part of the light that the widget shows too.
  private var sharedSky: SharedSky {
    SharedSky(
      form: lightForm,
      coordinate: observerLocation.isEstimated ? nil : observerLocation.coordinate
    )
  }

  var body: some View {
    // Read outside the stack, so the toolbar does not count as part of the display.
    GeometryReader { geometry in
      let display = LightDisplay(geometry)

      NavigationStack {
        ZStack {
          Color.black
            .ignoresSafeArea()
            // Reaches under the navigation bar, where the light itself has no frame.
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

          SkyLightView(
            form: lightForm,
            lightFrame: lightFrame,
            clock: clock,
            coordinate: observerLocation.coordinate,
            display: display,
            isActive: !lightTimer.isExpired && scenePhase == .active
          )
          .opacity(isLightRisen ? 1 : 0)
          .allowsHitTesting(false)

          if lightTimer.isExpired {
            LightRestView(onWake: lightTimer.wake)
              .ignoresSafeArea()
              .transition(.opacity)
          } else if !hasSeenLightIntroduction {
            LightIntroductionView {
              hasSeenLightIntroduction = true
              observerLocation.update()
              revealInterface()
            }
            .transition(.opacity.combined(with: .blurReplace))
          }

          ZStack {
            if isInterfaceVisible {
              HStack(spacing: 0) {
                BrightnessSlider(screenBrightness: appContainer.screenBrightness) { isMoving in
                  scheduleInterfaceHide(after: isMoving ? nil : .seconds(6))
                }
                Spacer(minLength: 0)
                TimeRuler(clock: clock) { isMoving in
                  scheduleInterfaceHide(after: isMoving ? nil : .seconds(6))
                }
              }
              .padding(.horizontal, 16)
              .padding(.top, 8)
              // Clears the raised sheet, or the low one where there is no more room.
              .padding(.bottom, display.size.height > display.size.width ? 320 : 100)
              .frame(maxWidth: .infinity, maxHeight: .infinity)
              .transition(BlurFade())
            }
          }
          // An animation from outside the navigation stack does not reach in here.
          .animation(.smooth, value: isInterfaceVisible)
        }
        .background {
          // The empty bar would take the taps meant for the light behind it.
          NavigationBarInteraction(isEnabled: isInterfaceVisible)
        }
        .toolbar {
          ToolbarItem(placement: .topBarTrailing) {
            LightSettingsButton(isVisible: isInterfaceVisible) {
              isSettingsPresented = true
            }
          }
          // The button brings its own glass, which leaves together with it.
          .sharedBackgroundVisibility(.hidden)
        }
      }
      .sheet(isPresented: $isInterfaceVisible, onDismiss: { interfaceHideTask?.cancel() }) {
        LightControls(
          form: $lightForm,
          lightFrame: $lightFrame,
          clock: clock,
          coordinate: observerLocation.coordinate,
          display: display,
          timer: lightTimer,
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
    // Opening and leaving the app are when the widget is most likely seen next,
    // and iOS may have delayed the light it made by itself.
    .onChange(of: scenePhase, initial: true) { _, newPhase in
      switch newPhase {
      case .active, .background:
        WidgetCenter.shared.reloadTimelines(ofKind: SharedSky.widgetKind)
      case .inactive:
        break
      @unknown default:
        break
      }
    }
    .onChange(of: sharedSky, initial: true) { _, sky in
      guard let defaults = UserDefaults(suiteName: SharedSky.appGroup),
        SharedSky(from: defaults) != sky
      else { return }
      sky.write(to: defaults)
      WidgetCenter.shared.reloadTimelines(ofKind: SharedSky.widgetKind)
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

/// Blurs in and out in place. `blurReplace` also scales, which would move the
/// columns at the two edges toward each other.
private struct BlurFade: Transition {

  func body(content: Content, phase: TransitionPhase) -> some View {
    content
      .blur(radius: phase.isIdentity ? 0 : 12)
      .opacity(phase.isIdentity ? 1 : 0)
  }
}

/// The gear in the navigation bar, whose glass forms and dissolves in place.
///
/// UIKit moves a navigation bar with an animation of its own that SwiftUI cannot
/// replace. The bar therefore stays, empty, and only the button in it comes and goes.
private struct LightSettingsButton: View {

  let isVisible: Bool
  let onOpen: @MainActor @Sendable () -> Void

  var body: some View {
    GlassEffectContainer {
      ZStack {
        if isVisible {
          Button(action: onOpen) {
            Label("Settings", systemImage: "gearshape")
              .labelStyle(.iconOnly)
              .font(.title3)
              .frame(width: 44, height: 44)
              .contentShape(Circle())
          }
          .buttonStyle(.plain)
          .glassEffect(.regular.interactive(), in: .circle)
          .glassEffectTransition(.materialize)
          .accessibilityIdentifier("light.settings")
        }
      }
      // Keeps the size of the bar item while the button is away.
      .frame(width: 44, height: 44)
    }
    .animation(.bouncy, value: isVisible)
  }
}

/// Lets touches through the navigation bar around it while `isEnabled` is false.
///
/// SwiftUI has no way to do this for a bar that stays visible.
private struct NavigationBarInteraction: UIViewControllerRepresentable {

  let isEnabled: Bool

  func makeUIViewController(context: Context) -> Controller {
    Controller()
  }

  func updateUIViewController(_ controller: Controller, context: Context) {
    controller.isBarInteractionEnabled = isEnabled
  }

  final class Controller: UIViewController {

    var isBarInteractionEnabled = true {
      didSet { apply() }
    }

    // The first update arrives before the controller joins the navigation stack.
    override func viewIsAppearing(_ animated: Bool) {
      super.viewIsAppearing(animated)
      apply()
    }

    private func apply() {
      navigationController?.navigationBar.isUserInteractionEnabled = isBarInteractionEnabled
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
        Text("DUSKLIT")
          .font(.caption.weight(.semibold))
          .tracking(2.4)
          .foregroundStyle(.white.opacity(0.68))

        Text("Set down your screen.\nLet it glow.")
          .font(.largeTitle.weight(.semibold))
          .foregroundStyle(Color(red: 0.97, green: 0.96, blue: 0.93))
          .fixedSize(horizontal: false, vertical: true)

        Text(
          "The light of the sky above you now, changing with the sun and the moon. Dusklit uses your approximate location to follow it."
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
