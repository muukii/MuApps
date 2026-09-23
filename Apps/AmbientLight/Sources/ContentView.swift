import SwiftUI

struct ContentView: View {

  @AppStorage("currentPage") private var currentPage = LightScene.ambientFog.rawValue
  @AppStorage("hasSeenLightIntroduction") private var hasSeenLightIntroduction = false

  @Environment(AppContainer.self) private var appContainer
  @Environment(\.scenePhase) private var scenePhase

  @State private var isInterfaceVisible = false
  @State private var isSceneBrowserVisible = false
  @State private var isAdjustmentVisible = false
  @State private var isTimerPresented = false
  @State private var lightTimer = LightTimer()
  @State private var interfaceHideTask: Task<Void, Never>?
  @State private var scrollPosition = ScrollPosition(idType: Int.self)

  private let interfaceHideDelay: Duration = .seconds(6)

  init() {
    // Seed the position before the first layout so a saved scene restores
    // without briefly displaying the first carousel item.
    let initialPage = LightScene(rawValue: currentPage)?.rawValue
      ?? LightScene.ambientFog.rawValue
    _scrollPosition = State(initialValue: ScrollPosition(id: initialPage))
  }

  private var selectedScene: LightScene {
    LightScene(rawValue: scrollPosition.viewID(type: Int.self) ?? currentPage) ?? .ambientFog
  }

  var body: some View {
    GeometryReader { proxy in
      ZStack {
        Color.black

        Carousel(
          scrollPosition: $scrollPosition,
          isScrollEnabled: isSceneBrowserVisible,
          margin: isSceneBrowserVisible
            ? Self.sceneBrowserMargin(for: proxy.size.width)
            : 0
        ) {
          ForEach(LightScene.allCases) { scene in
            LightSceneContent(
              scene: scene,
              isActive: scene == selectedScene
                && !lightTimer.isExpired
                && scenePhase == .active,
              isBrowsing: isSceneBrowserVisible,
              safeAreaInsets: proxy.safeAreaInsets,
              isAdjustmentVisible: $isAdjustmentVisible
            )
            .allowsHitTesting(!isSceneBrowserVisible)
            .id(scene.rawValue)
          }
          .padding(.vertical, isSceneBrowserVisible ? 128 : 0)
        }
        // The carousel owns the full light canvas. Each scene receives the
        // window's original safe area so its controls can remain inside it.
        .ignoresSafeArea(.container)
        .contentShape(Rectangle())
        .gesture(
          TapGesture().onEnded(revealInterface),
          isEnabled: hasSeenLightIntroduction
            && !lightTimer.isExpired
            && !isAdjustmentVisible
            && !isInterfaceVisible
            && !isSceneBrowserVisible
        )
        .simultaneousGesture(
          LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            guard hasSeenLightIntroduction, !lightTimer.isExpired else { return }
            openSceneBrowser()
          }
        )
        .allowsHitTesting(!lightTimer.isExpired)

        if lightTimer.isExpired {
          LightRestView(onWake: lightTimer.wake)
            .transition(.opacity)
        } else if !hasSeenLightIntroduction {
          LightIntroductionView {
            hasSeenLightIntroduction = true
            revealInterface()
          }
          .transition(.opacity.combined(with: .blurReplace))
        } else if !isAdjustmentVisible && (isInterfaceVisible || isSceneBrowserVisible) {
          LightInterfaceOverlay(
            scene: selectedScene,
            isBrowsingScenes: isSceneBrowserVisible,
            isTimerRunning: lightTimer.isRunning,
            onOpenScenes: openSceneBrowser,
            onOpenAdjustment: openAdjustment,
            onOpenTimer: openTimer,
            onFinishBrowsing: finishSceneBrowsing,
            onDismissInterface: hideInterface
          )
          .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .bottom)))
        }
      }
      .animation(.smooth, value: hasSeenLightIntroduction)
      .animation(.smooth, value: isInterfaceVisible)
      .animation(
        .spring(duration: 0.44, bounce: 0.06),
        value: isSceneBrowserVisible
      )
      .animation(.smooth, value: isAdjustmentVisible)
      .animation(.easeInOut(duration: 0.8), value: lightTimer.isExpired)
    }
    .sheet(isPresented: $isTimerPresented, onDismiss: revealInterface) {
      LightTimerView(timer: lightTimer)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
    .onChange(of: scrollPosition.viewID(type: Int.self)) { _, page in
      guard let page, LightScene(rawValue: page) != nil, currentPage != page else { return }
      currentPage = page
    }
    .onChange(of: currentPage) { _, _ in
      isAdjustmentVisible = false
      if !isSceneBrowserVisible {
        revealInterface()
      }
    }
    .onChange(of: isAdjustmentVisible) { wasVisible, isVisible in
      if wasVisible && !isVisible && !isTimerPresented {
        revealInterface()
      }
    }
    .onChange(of: lightTimer.isExpired, initial: true) { _, isExpired in
      appContainer.setLightEmissionActive(!isExpired)
      if isExpired {
        interfaceHideTask?.cancel()
        isInterfaceVisible = false
        isSceneBrowserVisible = false
        isAdjustmentVisible = false
        isTimerPresented = false
      }
    }
    .onChange(of: scenePhase) { _, newPhase in
      if newPhase == .active {
        lightTimer.reconcile()
      }
    }
    .onAppear {
      appContainer.setScenePhase(scenePhase)
      // Retired scene identifiers return to the first available light.
      if LightScene(rawValue: currentPage) == nil {
        currentPage = LightScene.ambientFog.rawValue
      }
      if hasSeenLightIntroduction {
        revealInterface()
      }
    }
    .onDisappear {
      interfaceHideTask?.cancel()
    }
  }

  private static func sceneBrowserMargin(for width: CGFloat) -> CGFloat {
    return min(max(width * 0.16, 56), 180)
  }

  private func openSceneBrowser() {
    interfaceHideTask?.cancel()
    isAdjustmentVisible = false
    isInterfaceVisible = true
    isSceneBrowserVisible = true
  }

  private func finishSceneBrowsing() {
    isSceneBrowserVisible = false
    revealInterface()
  }

  private func openAdjustment() {
    interfaceHideTask?.cancel()
    isInterfaceVisible = false
    isSceneBrowserVisible = false
    isAdjustmentVisible = true
  }

  private func openTimer() {
    interfaceHideTask?.cancel()
    isTimerPresented = true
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
        guard !Task.isCancelled, !isSceneBrowserVisible, !isAdjustmentVisible,
              !isTimerPresented else { return }
        isInterfaceVisible = false
      } catch {
        // Cancellation is expected whenever the interface is used again.
      }
    }
  }
}

/// Keeps each shader scene in a stable view identity while the carousel changes mode.
///
/// The full-bleed scroll viewport has no safe area of its own. Restoring the
/// window's insets here lets `Display` place its controls safely while the
/// shader surface continues to opt into edge-to-edge rendering.
private struct LightSceneContent: View {

  let scene: LightScene
  let isActive: Bool
  let isBrowsing: Bool
  let safeAreaInsets: EdgeInsets
  @Binding var isAdjustmentVisible: Bool

  var body: some View {
    sceneBody
      .safeAreaPadding(safeAreaInsets)
      .clipShape(
        RoundedRectangle(
          cornerRadius: isBrowsing ? 30 : 0,
          style: .continuous
        )
      )
      .overlay {
        RoundedRectangle(
          cornerRadius: isBrowsing ? 30 : 0,
          style: .continuous
        )
        .stroke(.white.opacity(isBrowsing ? 0.18 : 0), lineWidth: 1)
      }
      .animation(.spring(duration: 0.44, bounce: 0.06), value: isBrowsing)
  }

  @ViewBuilder
  private var sceneBody: some View {
    switch scene {
    case .ambientFog:
      PatternAmbientFog(
        isActive: isActive,
        isAdjustmentVisible: $isAdjustmentVisible
      )
    case .aurora:
      PatternAurora(
        isActive: isActive,
        isAdjustmentVisible: $isAdjustmentVisible
      )
    case .plasma:
      PatternPlasma(
        isActive: isActive,
        isAdjustmentVisible: $isAdjustmentVisible
      )
    }
  }
}

/// The transient top label and bottom controls shown over the light canvas.
private struct LightInterfaceOverlay: View {

  let scene: LightScene
  let isBrowsingScenes: Bool
  let isTimerRunning: Bool
  let onOpenScenes: @MainActor @Sendable () -> Void
  let onOpenAdjustment: @MainActor @Sendable () -> Void
  let onOpenTimer: @MainActor @Sendable () -> Void
  let onFinishBrowsing: @MainActor @Sendable () -> Void
  let onDismissInterface: @MainActor @Sendable () -> Void

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    ZStack {
      LightInterfaceLegibilityLayer()

      if dynamicTypeSize.isAccessibilitySize && !isBrowsingScenes {
        AccessibleLightInterface(
          scene: scene,
          isTimerRunning: isTimerRunning,
          onOpenScenes: onOpenScenes,
          onOpenAdjustment: onOpenAdjustment,
          onOpenTimer: onOpenTimer,
          onDismissInterface: onDismissInterface
        )
      } else {
        VStack(alignment: .leading, spacing: 0) {
          SceneIdentityView(scene: scene)
            .allowsHitTesting(false)

          // Only the empty canvas dismisses the interface. Keeping this gesture
          // out of the control region prevents a dock button tap from also
          // triggering the background dismissal recognizer.
          Color.clear
            .contentShape(Rectangle())
            .onTapGesture(perform: onDismissInterface)
            .allowsHitTesting(!isBrowsingScenes)
            .frame(minHeight: 24)

          if isBrowsingScenes {
            SceneBrowserDock(onDone: onFinishBrowsing)
          } else {
            LightDock(
              isTimerRunning: isTimerRunning,
              onOpenScenes: onOpenScenes,
              onOpenAdjustment: onOpenAdjustment,
              onOpenTimer: onOpenTimer
            )
          }
        }
        .safeAreaPadding(.horizontal, 20)
        .safeAreaPadding(.vertical, 18)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
      }
    }
  }
}

/// Keeps scene information and large-text actions reachable in short windows.
fileprivate struct AccessibleLightInterface: View {

  let scene: LightScene
  let isTimerRunning: Bool
  let onOpenScenes: @MainActor @Sendable () -> Void
  let onOpenAdjustment: @MainActor @Sendable () -> Void
  let onOpenTimer: @MainActor @Sendable () -> Void
  let onDismissInterface: @MainActor @Sendable () -> Void

  var body: some View {
    GeometryReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          SceneIdentityView(scene: scene)

          Color.clear
            .contentShape(Rectangle())
            .onTapGesture(perform: onDismissInterface)
            .frame(minHeight: 24)

          LightDock(
            isTimerRunning: isTimerRunning,
            onOpenScenes: onOpenScenes,
            onOpenAdjustment: onOpenAdjustment,
            onOpenTimer: onOpenTimer
          )
        }
        .frame(minHeight: proxy.size.height)
      }
      .scrollBounceBehavior(.basedOnSize)
      .defaultScrollAnchor(.bottom)
    }
    .safeAreaPadding(.horizontal, 20)
    .safeAreaPadding(.vertical, 18)
    .frame(maxWidth: 720)
    .frame(maxWidth: .infinity)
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

/// The current scene's ordered position, name, and material description.
private struct SceneIdentityView: View {

  let scene: LightScene

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(scene.positionText)
        .font(.caption.monospacedDigit().weight(.semibold))
        .tracking(1.4)
        .foregroundStyle(.white.opacity(0.66))

      Text(scene.title)
        .font(.system(.title2, design: .serif, weight: .medium))
        .foregroundStyle(Color(red: 0.97, green: 0.96, blue: 0.93))

      Text(scene.summary)
        .font(.subheadline)
        .foregroundStyle(.white.opacity(0.7))
    }
    .shadow(color: .black.opacity(0.55), radius: 12, y: 2)
  }
}

/// The three root actions Calm Light exposes without covering the artwork.
private struct LightDock: View {

  let isTimerRunning: Bool
  let onOpenScenes: @MainActor @Sendable () -> Void
  let onOpenAdjustment: @MainActor @Sendable () -> Void
  let onOpenTimer: @MainActor @Sendable () -> Void

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 12))
      : AnyLayout(HStackLayout(spacing: 0))
    let shape = RoundedRectangle(
      cornerRadius: dynamicTypeSize.isAccessibilitySize ? 32 : 100,
      style: .continuous
    )

    layout {
      LightDockButton(
        title: "Scenes",
        systemImage: "square.stack.3d.up",
        action: onOpenScenes
      )

      LightDockButton(
        title: "Adjust",
        systemImage: "circle.grid.cross",
        action: onOpenAdjustment
      )

      LightDockButton(
        title: "Timer",
        systemImage: isTimerRunning ? "timer.circle.fill" : "timer",
        isActive: isTimerRunning,
        action: onOpenTimer
      )
    }
    .padding(6)
    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? 560 : 360)
    .background(.black.opacity(0.2), in: shape)
    .glassEffect(.regular.interactive(), in: shape)
    .frame(maxWidth: .infinity)
  }
}

/// One equally-sized action inside the Light Dock.
private struct LightDockButton: View {

  let title: LocalizedStringResource
  let systemImage: String
  var isActive = false
  let action: @MainActor @Sendable () -> Void

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    Button(action: action) {
      let layout = dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(HStackLayout(spacing: 12))
        : AnyLayout(VStackLayout(spacing: 4))

      layout {
        Image(systemName: systemImage)
          .font(.body.weight(.medium))
          .symbolEffect(.pulse, value: isActive)

        Text(title)
          .font(.caption.weight(.medium))
      }
      .foregroundStyle(isActive ? Color.orange : .white)
      .frame(maxWidth: .infinity, minHeight: 52)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}

/// Controls shown while the full-size carousel itself acts as the scene picker.
private struct SceneBrowserDock: View {

  let onDone: @MainActor @Sendable () -> Void

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let shape = RoundedRectangle(
      cornerRadius: dynamicTypeSize.isAccessibilitySize ? 32 : 100,
      style: .continuous
    )

    HStack(spacing: 16) {
      Label("Swipe to choose a light", systemImage: "arrow.left.and.right")
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.white.opacity(0.78))
        .fixedSize(horizontal: false, vertical: true)

      Spacer(minLength: 8)

      Button("Done", action: onDone)
        .buttonStyle(.glassProminent)
    }
    .padding(8)
    .padding(.leading, 10)
    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : 520)
    .background(.black.opacity(0.2), in: shape)
    .glassEffect(.regular, in: shape)
    .frame(maxWidth: .infinity)
  }
}

/// First-run product introduction layered directly over the selected live scene.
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
fileprivate struct LightIntroductionContent: View {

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

        Text("Choose a scene, shape its light, and let a timer end the glow quietly.")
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

/// Three concrete capabilities introduced before the live controls appear.
private struct IntroductionFeatureStrip: View {

  var body: some View {
    ViewThatFits {
      HStack(spacing: 20) {
        IntroductionFeature(title: "Scenes", systemImage: "square.stack.3d.up")
        IntroductionFeature(title: "Adjust", systemImage: "circle.grid.cross")
        IntroductionFeature(title: "Timer", systemImage: "timer")
      }

      VStack(alignment: .leading, spacing: 12) {
        IntroductionFeature(title: "Scenes", systemImage: "square.stack.3d.up")
        IntroductionFeature(title: "Adjust", systemImage: "circle.grid.cross")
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

/// Timer durations stack at accessibility text sizes so every label remains readable.
fileprivate struct TimerPresetButtons: View {

  let onSelect: @MainActor @Sendable (LightTimer.Preset) -> Void

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 10))
      : AnyLayout(HStackLayout(spacing: 10))

    layout {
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
