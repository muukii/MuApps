import SwiftUI

/// The controls of the light, in a sheet that rests low and can be pulled up.
///
/// At its low height it only adjusts the screen brightness, so almost all of the
/// light stays in view. Pulling it up continues the same column with the looks
/// of the light and the timer.
struct LightControls: View {

  @Binding var form: SkyLightForm
  @Binding var lightFrame: SkyLightFrame
  let clock: SkyClock
  let coordinate: GeographicCoordinate
  let display: LightDisplay
  let timer: LightTimer
  let screenBrightness: ScreenBrightness
  let isLocationDenied: Bool
  let isLocationEstimated: Bool
  /// Opened from the toolbar, but presented here: the controls are on top.
  @Binding var isSettingsPresented: Bool
  /// Called on each use with how long the controls should stay, or `nil` to
  /// keep them until the next call.
  let onUse: @MainActor @Sendable (_ stay: Duration?) -> Void

  @State private var isRaised = false
  @State private var lowHeight: CGFloat = 76
  @State private var fullHeight: CGFloat = 272

  var body: some View {
    let sky = SkyEphemeris(date: clock.settledSkyDate(), coordinate: coordinate)

    ScrollView {
      VStack(spacing: 20) {
        BrightnessRow(
          screenBrightness: screenBrightness,
          onEditingChanged: use(isHeld:)
        )
        .onGeometryChange(for: CGFloat.self, of: \.size.height) {
          lowHeight = $0 + 32
        }

        LookPicker(
          form: $form,
          lightFrame: $lightFrame,
          sky: sky,
          coordinate: coordinate,
          display: display
        )
        .fadesAtSheetEdge()

        TimerRow(timer: timer) { use() }
          .fadesAtSheetEdge()

        #if DEBUG
        SkyLightGlassPicker()
          .fadesAtSheetEdge()
        #endif
      }
      .padding(.horizontal, 24)
      .padding(.top, 20)
      .padding(.bottom, 8)
      .onGeometryChange(for: CGFloat.self, of: \.size.height) {
        fullHeight = $0
      }
      .frame(maxWidth: 480)
      .frame(maxWidth: .infinity)
    }
    .scrollBounceBehavior(.basedOnSize)
    .scrollIndicators(.hidden)
    // iPhone Duo reserves the edge beside its outer camera all the way down.
    // The sheet lies below the camera, so its column stays centered.
    .ignoresSafeArea(.container, edges: .horizontal)
    .onGeometryChange(for: CGFloat.self, of: \.size.height) { _ in
      // Reported all the way through a pull, so the sheet never leaves the hand.
      use()
    }
    .onChange(of: isRaised) { use() }
    .onChange(of: form) { use() }
    .onChange(of: lightFrame) { use() }
    .presentationDetents(
      [.height(lowHeight), .height(fullHeight)],
      selection: Binding(
        get: { .height(isRaised ? fullHeight : lowHeight) },
        set: { isRaised = $0 == .height(fullHeight) }
      )
    )
    .presentationDragIndicator(.visible)
    .presentationBackgroundInteraction(.enabled)
    // Otherwise a phone on its side turns the sheet into a cover over the light.
    .presentationCompactAdaptation(horizontal: .sheet, vertical: .sheet)
    .background(StraightSheetDismissal())
    .statusBarHidden()
    .onChange(of: isSettingsPresented) { use() }
    .sheet(isPresented: $isSettingsPresented) {
      LightSettingsView(
        skyDate: clock.settledSkyDate(),
        coordinate: coordinate,
        isLocationDenied: isLocationDenied,
        isLocationEstimated: isLocationEstimated
      )
    }
  }

  private func use(isHeld: Bool = false) {
    // Raised, the controls are being read and chosen from, which takes longer.
    onUse(isHeld || isSettingsPresented ? nil : .seconds(isRaised ? 15 : 6))
  }
}

/// Makes the sheet that holds it leave straight down, and all the way.
///
/// On iOS 27.2 the default dismissal moves a sheet to the right by its side
/// margin and stops it short of the display's edge by its bottom margin. A sheet
/// as low as this one has wide margins and little way to fall, so both show.
/// This reads where the dismissal is taking the sheet and adds only what is
/// missing, which is nothing once the system gets there by itself.
private struct StraightSheetDismissal: UIViewControllerRepresentable {

  func makeUIViewController(context: Context) -> Controller { Controller() }

  func updateUIViewController(_ controller: Controller, context: Context) {}

  final class Controller: UIViewController {

    override func viewWillDisappear(_ animated: Bool) {
      super.viewWillDisappear(animated)

      var sheet: UIViewController = self
      while let parent = sheet.parent { sheet = parent }

      guard
        sheet.isBeingDismissed,
        let sheetView = sheet.viewIfLoaded,
        let container = sheet.presentationController?.containerView
      else { return }

      let start = sheetView.convert(sheetView.bounds, to: container)

      sheet.transitionCoordinator?.animate { _ in
        let end = sheetView.convert(sheetView.bounds, to: container)
        container.transform = CGAffineTransform(
          translationX: start.midX - end.midX,
          y: max(0, container.bounds.maxY - end.minY)
        )
      } completion: { context in
        if context.isCancelled { container.transform = .identity }
      }
    }
  }
}

/// Adjusts the device's screen brightness.
private struct BrightnessRow: View {

  let screenBrightness: ScreenBrightness
  let onEditingChanged: @MainActor @Sendable (_ isEditing: Bool) -> Void

  var body: some View {
    Slider(
      value: Binding(
        get: { screenBrightness.level },
        set: { screenBrightness.setLevel($0) }
      ),
      in: 0...1
    ) {
      Text("Screen Brightness")
    } minimumValueLabel: {
      Image(systemName: "sun.min")
    } maximumValueLabel: {
      Image(systemName: "sun.max")
    } onEditingChanged: {
      onEditingChanged($0)
    }
    .sliderThumbVisibility(.hidden)
    .accessibilityIdentifier("light.screenBrightness")
    .frame(minHeight: 44)
  }
}

/// Fades a row in as the sheet uncovers it, and out as the sheet covers it.
private struct SheetEdgeFade: ViewModifier {

  @State private var opacity = 0.0

  func body(content: Content) -> some View {
    content
      .opacity(opacity)
      .onGeometryChange(for: Double.self) { row in
        let uncovered = row.bounds(of: .scrollView)?.maxY ?? 0
        // A row taller than this must not wait for its end to be seen.
        let distance = min(max(row.size.height, 1), 80)
        return min(max(uncovered / distance, 0), 1)
      } action: {
        opacity = $0
      }
      // The sheet settles its layout at once, so the row follows on its own.
      .animation(.smooth(duration: 0.3), value: opacity)
  }
}

extension View {
  fileprivate func fadesAtSheetEdge() -> some View {
    modifier(SheetEdgeFade())
  }
}

/// Chooses how the light lies and, separately, the outline that holds it.
///
/// Each picture shows what a tap on it leads to: its own option together with
/// the current choice on the other side.
private struct LookPicker: View {

  @Binding var form: SkyLightForm
  @Binding var lightFrame: SkyLightFrame
  let sky: SkyEphemeris
  let coordinate: GeographicCoordinate
  let display: LightDisplay

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 20))
      : AnyLayout(HStackLayout(alignment: .top, spacing: 24))

    layout {
      LookOptions(title: "Light", selection: $form, optionTitle: \.title) {
        picture(form: $0, lightFrame: lightFrame)
      }
      LookOptions(title: "Frame", selection: $lightFrame, optionTitle: \.title) {
        picture(form: form, lightFrame: $0)
      }
    }
  }

  private func picture(form: SkyLightForm, lightFrame: SkyLightFrame) -> LookPicture {
    LookPicture(
      form: form,
      lightFrame: lightFrame,
      sky: sky,
      coordinate: coordinate,
      display: display
    )
  }
}

/// One side of the look: its name over a picture of each option.
private struct LookOptions<Option: CaseIterable & Identifiable & Equatable>: View
where Option.AllCases: RandomAccessCollection {

  let title: LocalizedStringResource
  @Binding var selection: Option
  let optionTitle: KeyPath<Option, LocalizedStringResource>
  let picture: (Option) -> LookPicture

  var body: some View {
    VStack(spacing: 8) {
      Text(title)
        .font(.footnote.weight(.semibold))
        .accessibilityHidden(true)

      HStack(alignment: .top, spacing: 0) {
        ForEach(Option.allCases) { option in
          let isChosen = option == selection

          Button {
            selection = option
          } label: {
            VStack(spacing: 4) {
              picture(option)
                .clipShape(.rect(cornerRadius: 10))
                .padding(4)
                .overlay {
                  RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(.white, lineWidth: 2)
                    .opacity(isChosen ? 1 : 0)
                }

              Text(option[keyPath: optionTitle])
                .font(.footnote.weight(.medium))
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
          }
          .buttonStyle(LookButtonStyle())
          .accessibilityAddTraits(isChosen ? .isSelected : [])
        }
      }
    }
    .animation(.snappy, value: selection)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(Text(title))
  }
}

private struct LookButtonStyle: ButtonStyle {

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.95 : 1)
      .animation(.snappy(duration: 0.2), value: configuration.isPressed)
  }
}

/// The display in small, with the light it would show at the time of the sky.
///
/// The light is kept as an image. Drawn live, its content is discarded as soon
/// as the sheet settles on a height that leaves it out, which turns the picture
/// black while it is still moving out of view.
private struct LookPicture: View {

  let form: SkyLightForm
  let lightFrame: SkyLightFrame
  let sky: SkyEphemeris
  let coordinate: GeographicCoordinate
  let display: LightDisplay

  /// Everything that changes the picture.
  private struct Subject: Equatable {
    let form: SkyLightForm
    let lightFrame: SkyLightFrame
    let composition: SkyComposition
  }

  @Environment(\.displayScale) private var displayScale
  @State private var image: CGImage?

  /// Pictures of a wide display would not fit four in a row at this length.
  private var longerSide: CGFloat { display.size.width > display.size.height ? 80 : 112 }

  var body: some View {
    let scale = longerSide / max(display.size.width, display.size.height, 1)
    let light = lightFrame.lightSize(in: display.size, safeAreaInsets: display.safeAreaInsets)
    let size = CGSize(width: light.width * scale, height: light.height * scale)
    let composition = SkyComposition(sky: sky, coordinate: coordinate, size: size)

    ZStack {
      Color.black
      if let image {
        Image(decorative: image, scale: displayScale)
          .id(ObjectIdentifier(image))
          .transition(.opacity)
      }
    }
    .frame(width: display.size.width * scale, height: display.size.height * scale)
    .animation(.smooth(duration: 0.3), value: image)
    .onChange(
      of: Subject(form: form, lightFrame: lightFrame, composition: composition),
      initial: true
    ) {
      guard size.width > 0, size.height > 0 else { return }
      let renderer = ImageRenderer(
        content: SkyLightSurface(
          form: form,
          lightFrame: lightFrame,
          composition: composition,
          size: size,
          motionTime: 0,
          exposure: 1
        )
        .environment(\.displayScale, displayScale)
      )
      renderer.scale = displayScale
      // The shader answers in linear light, like the color mode it is drawn with.
      renderer.colorMode = .extendedLinear
      image = renderer.cgImage
    }
  }
}

/// Starts the light timer, or counts it down.
private struct TimerRow: View {

  let timer: LightTimer
  let onUse: @MainActor @Sendable () -> Void

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(spacing: 8))

    layout {
      Image(systemName: "timer")
        .font(.title3)
        .padding(.trailing, 8)
        .accessibilityHidden(true)

      if let endDate = timer.endDate {
        Text(endDate, style: .timer)
          .font(.headline)
          .monospacedDigit()
          .frame(maxWidth: .infinity, alignment: .leading)

        Button("Stop Timer") {
          timer.cancel()
          onUse()
        }
      } else {
        ForEach(LightTimer.Preset.allCases) { preset in
          Button {
            timer.start(preset)
            onUse()
          } label: {
            Text(preset.title)
              .frame(maxWidth: .infinity)
          }
        }
      }
    }
    .font(.subheadline.weight(.medium))
    .lineLimit(1)
    .buttonStyle(.bordered)
    .buttonBorderShape(.capsule)
    .controlSize(.large)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Light Timer")
  }
}
