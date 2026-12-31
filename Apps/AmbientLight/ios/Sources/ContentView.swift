import SwiftUI
import WidgetKit

struct ContentView: View {

  @AppStorage("hasSeenLightIntroduction") private var hasSeenLightIntroduction =
    false
  @AppStorage(SkyLightForm.storageKey) private var lightForm = SkyLightForm.edge
  @AppStorage(SkyLightFrame.storageKey) private var lightFrame = SkyLightFrame.fullScreen
  @AppStorage(WeatherReport.storageKey) private var isWeatherWanted = false

  @Environment(AppContainer.self) private var appContainer
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.accessibilityReduceMotion) private var reducesMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled

  @State private var introductionStep: LightIntroductionStep?
  /// The day the first launch plays. It stays after it has passed, since taking
  /// it away replaces the light, which would show.
  @State private var dayPassage: DayPassage?
  /// The controls and the toolbar, which come and go together.
  @State private var isInterfaceVisible = false
  @State private var presentedScreen: LightScreen?
  @State private var lightTimer = LightTimer()
  @State private var interfaceHideTask: Task<Void, Never>?
  @State private var isLightRisen = false
  @State private var clock = SkyClock()
  @State private var fingers = SkyFingers()

  private var observerLocation: ObserverLocation { appContainer.observerLocation }

  private var isLightTouchable: Bool { hasSeenLightIntroduction && !lightTimer.isExpired }

  /// The place whose weather is wanted. A place that is only a guess has none.
  private var weatherPlace: GeographicCoordinate? {
    guard isWeatherWanted, observerLocation.isAuthorized, !observerLocation.isEstimated
    else { return nil }
    return observerLocation.coordinate
  }

  /// Whether the weather or location was turned off. After "Allow Once" has ended the
  /// place is still known, so its stored weather waits for the next permission.
  private var isWeatherUnwanted: Bool {
    !isWeatherWanted || observerLocation.isEstimated
  }

  /// The weather to write on the light. It gives way to the controls and the
  /// introduction.
  private var forecast: WeatherForecast? {
    guard !isInterfaceVisible, isLightRisen, introductionStep == nil, !lightTimer.isExpired
    else { return nil }
    #if DEBUG
    if let sample = SampleWeather.launchChoice { return sample.forecast(from: clock.present()) }
    #endif
    return weatherPlace.flatMap {
      appContainer.weatherReport.forecast(for: $0, at: clock.present())
    }
  }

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
              // A finger that stays pulls the light and leaves the controls alone.
              LongPressGesture(
                minimumDuration: SkyFingers.holdDuration, maximumDistance: .infinity
              )
              .exclusively(
                before: TapGesture().onEnded {
                  if isInterfaceVisible {
                    hideInterface()
                  } else {
                    revealInterface()
                  }
                }
              ),
              isEnabled: isLightTouchable
            )
            .modifier(
              SkyPullGesture(
                fingers: fingers, displaySize: display.size, isEnabled: isLightTouchable)
            )

          SkyLightView(
            form: lightForm,
            lightFrame: lightFrame,
            clock: clock,
            fingers: fingers,
            coordinate: observerLocation.coordinate,
            display: display,
            isActive: !lightTimer.isExpired && scenePhase != .background,
            passage: dayPassage,
            headroomShare: introductionStep == nil ? 1 : 0
          )
          .opacity(isLightRisen ? 1 : 0)
          .allowsHitTesting(false)

          let forecast = forecast
          ZStack {
            if let forecast {
              WeatherOverlay(
                forecast: forecast,
                clock: clock,
                coordinate: observerLocation.coordinate,
                display: display
              )
              .transition(.opacity)
            }
          }
          .ignoresSafeArea()
          .allowsHitTesting(false)
          .animation(.smooth, value: forecast != nil)

          if lightTimer.isExpired {
            LightRestView(onWake: lightTimer.wake)
              .ignoresSafeArea()
              .transition(.opacity)
          } else if let introductionStep {
            LightIntroductionView(
              step: introductionStep,
              clock: clock,
              onArrive: { showIntroduction(.words) },
              onSkip: {
                dayPassage = nil
                showIntroduction(.words)
              },
              onContinue: {
                hasSeenLightIntroduction = true
                observerLocation.update()
                showIntroduction(.hint)
              },
              onShowControls: revealInterface,
              onLeaveHint: { showIntroduction(nil) }
            )
            .transition(.opacity)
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
            LightToolbarButton(
              title: "Share",
              systemImage: "square.and.arrow.up",
              identifier: "light.share",
              isVisible: isInterfaceVisible,
              onOpen: openPoster
            )
          }
          // The buttons bring their own glass, which leaves together with them.
          .sharedBackgroundVisibility(.hidden)

          ToolbarItem(placement: .topBarTrailing) {
            LightToolbarButton(
              title: "Settings",
              systemImage: "gearshape",
              identifier: "light.settings",
              isVisible: isInterfaceVisible
            ) {
              presentedScreen = .settings
            }
          }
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
          presentedScreen: $presentedScreen,
          onUse: scheduleInterfaceHide(after:)
        )
      }
    }
    // The light reaches the edges, so the Home indicator would stay on top of it.
    .persistentSystemOverlays(isInterfaceVisible ? .automatic : .hidden)
    .animation(.smooth, value: isInterfaceVisible)
    .animation(.smooth(duration: 0.8), value: lightTimer.isExpired)
    .onChange(of: lightTimer.isExpired, initial: true) { _, isExpired in
      appContainer.setLightEmissionActive(!isExpired)
      if isExpired {
        presentedScreen = nil
        hideInterface()
      }
    }
    .task(
      id: WeatherWatch(
        place: weatherPlace,
        isUnwanted: isWeatherUnwanted,
        isActive: scenePhase == .active && !lightTimer.isExpired
      )
    ) {
      if isWeatherUnwanted { appContainer.weatherReport.forget() }
      guard let place = weatherPlace, scenePhase == .active, !lightTimer.isExpired else { return }
      await appContainer.weatherReport.follow(place) { clock.present() }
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
      } else if reducesMotion || isVoiceOverEnabled {
        introductionStep = .words
      } else {
        let passage = DayPassage(
          coordinate: observerLocation.coordinate,
          start: .now,
          arrival: clock.present(at: .now + DayPassage.duration)
        )
        dayPassage = passage
        introductionStep = .passing(passage)
      }
    }
    .onDisappear {
      interfaceHideTask?.cancel()
    }
  }

  /// Keeps the light as it is at this moment, also while the poster is adjusted.
  private func openPoster() {
    let now = Date.now
    presentedScreen = .poster(
      PosterMoment(
        date: clock.skyDate(at: now),
        timeZone: .current,
        coordinate: observerLocation.coordinate,
        form: lightForm,
        pattern: SkyPattern(date: clock.present(at: now)),
        motionTime: reducesMotion ? 0 : clock.motionTime(at: now)
      )
    )
  }

  private func showIntroduction(_ step: LightIntroductionStep?) {
    withAnimation(.smooth(duration: 1.2)) {
      introductionStep = step
    }
  }

  private func hideInterface() {
    interfaceHideTask?.cancel()
    isInterfaceVisible = false
  }

  private func revealInterface() {
    guard isLightTouchable else { return }

    showIntroduction(nil)
    isInterfaceVisible = true
    scheduleInterfaceHide(after: .seconds(6))
  }

  private func scheduleInterfaceHide(after stay: Duration?) {
    interfaceHideTask?.cancel()
    // The ruler or the brightness may come to rest under a screen opened meanwhile.
    // Closing the screen counts as a use and schedules again.
    guard let stay, presentedScreen == nil else { return }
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

/// What decides whether the weather is asked for, and where.
private struct WeatherWatch: Equatable {
  let place: GeographicCoordinate?
  let isUnwanted: Bool
  let isActive: Bool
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

/// A button in the navigation bar, whose glass forms and dissolves in place.
///
/// UIKit moves a navigation bar with an animation of its own that SwiftUI cannot
/// replace. The bar therefore stays, empty, and only the button in it comes and goes.
private struct LightToolbarButton: View {

  let title: LocalizedStringKey
  let systemImage: String
  let identifier: String
  let isVisible: Bool
  let onOpen: @MainActor @Sendable () -> Void

  var body: some View {
    GlassEffectContainer {
      ZStack {
        if isVisible {
          Button(action: onOpen) {
            Label(title, systemImage: systemImage)
              .labelStyle(.iconOnly)
              .font(.title3)
              .frame(width: 44, height: 44)
              .contentShape(Circle())
          }
          .buttonStyle(.plain)
          .glassEffect(.regular.interactive(), in: .circle)
          .glassEffectTransition(.materialize)
          .accessibilityIdentifier(identifier)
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
