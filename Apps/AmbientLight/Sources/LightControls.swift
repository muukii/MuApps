import MapKit
import SwiftUI

/// The controls of the light, in a sheet that rests low and can be pulled up.
///
/// At its low height it only adjusts the screen brightness, so almost all of the
/// light stays in view. Pulling it up continues the same column with the looks
/// of the light, the timer, what the sky does and About.
struct LightControls: View {

  @Binding var form: SkyLightForm
  @Binding var lightFrame: SkyLightFrame
  let coordinate: GeographicCoordinate
  let display: LightDisplay
  let timer: LightTimer
  let screenBrightness: ScreenBrightness
  let isLocationDenied: Bool
  let isLocationEstimated: Bool
  /// Called on each use with how long the controls should stay, or `nil` to
  /// keep them until the next call.
  let onUse: @MainActor @Sendable (_ stay: Duration?) -> Void

  @State private var isAboutPresented = false
  @State private var isRaised = false
  /// The map loads from the network, so it waits until the sheet is pulled up.
  @State private var hasBeenPulled = false
  @State private var lowHeight: CGFloat = 76
  @State private var fullHeight: CGFloat = 372

  var body: some View {
    let sky = SkyEphemeris(date: SkyClock().skyDate(), coordinate: coordinate)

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

        HStack(spacing: 12) {
          PlaceRow(
            summary: SkyMoment(sky: sky).summary(sky: sky),
            coordinate: coordinate,
            isEstimated: isLocationEstimated,
            showsMap: hasBeenPulled
          )
          Button("About Calm Light", systemImage: "info.circle") {
            use(isHeld: true)
            isAboutPresented = true
          }
          .labelStyle(.iconOnly)
          .font(.title3)
          .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
          .contentShape(.rect)
        }
        .fadesAtSheetEdge()

        #if DEBUG
        MotionCandidatePicker()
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
    .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
      // Reported all the way through a pull, so the sheet never leaves the hand.
      use()
      if height > lowHeight + 40 {
        hasBeenPulled = true
      }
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
    .sheet(isPresented: $isAboutPresented, onDismiss: { use() }) {
      LightAboutView(isLocationDenied: isLocationDenied)
    }
  }

  private func use(isHeld: Bool = false) {
    // Raised, the controls are being read and chosen from, which takes longer.
    onUse(isHeld ? nil : .seconds(isRaised ? 15 : 6))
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

/// The display that the light fills, for drawing it in small.
nonisolated struct LightDisplay: Equatable {
  var size = CGSize.zero
  var safeAreaInsets = EdgeInsets()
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

/// Chooses how the light lies and the outline that holds it, by its picture.
private struct LookPicker: View {

  @Binding var form: SkyLightForm
  @Binding var lightFrame: SkyLightFrame
  let sky: SkyEphemeris
  let coordinate: GeographicCoordinate
  let display: LightDisplay

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(spacing: 12))
      : AnyLayout(HStackLayout(spacing: 0))

    layout {
      ForEach(SkyLightFrame.allCases) { lightFrame in
        HStack(spacing: 0) {
          ForEach(SkyLightForm.allCases) { form in
            let isChosen = form == self.form && lightFrame == self.lightFrame

            Button {
              self.form = form
              self.lightFrame = lightFrame
            } label: {
              VStack(spacing: 4) {
                LookPicture(
                  form: form,
                  lightFrame: lightFrame,
                  sky: sky,
                  coordinate: coordinate,
                  display: display
                )
                .clipShape(.rect(cornerRadius: 10))
                .padding(4)
                .overlay {
                  RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(.white, lineWidth: 2)
                    .opacity(isChosen ? 1 : 0)
                }

                Text(form.title)
                  .font(.footnote.weight(.medium))
              }
              .frame(maxWidth: .infinity)
              .contentShape(.rect)
            }
            .buttonStyle(LookButtonStyle())
            .accessibilityLabel(Text("\(Text(form.title)), \(Text(lightFrame.title))"))
            .accessibilityAddTraits(isChosen ? .isSelected : [])
          }
        }
      }
    }
    .animation(.snappy, value: form)
    .animation(.snappy, value: lightFrame)
  }
}

private struct LookButtonStyle: ButtonStyle {

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.95 : 1)
      .animation(.snappy(duration: 0.2), value: configuration.isPressed)
  }
}

/// The display in small, with the light it would show right now.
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
      }
    }
    .frame(width: display.size.width * scale, height: display.size.height * scale)
    .onChange(of: composition, initial: true) {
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

/// What the sky does, beside a small map of the place it is seen from.
private struct PlaceRow: View {

  let summary: LocalizedStringResource
  let coordinate: GeographicCoordinate
  let isEstimated: Bool
  let showsMap: Bool

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    let layout = dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
      : AnyLayout(HStackLayout(spacing: 16))

    layout {
      ZStack {
        Rectangle()
          .fill(.quaternary)
        if showsMap {
          PlaceMap(coordinate: coordinate, isEstimated: isEstimated)
            .transition(.opacity)
        }
      }
      .frame(width: 128, height: 80)
      .clipShape(.rect(cornerRadius: 14))
      .animation(.smooth, value: showsMap)

      VStack(alignment: .leading, spacing: 4) {
        Text(summary)
          .font(.subheadline)
        Text(isEstimated ? "Place estimated from your time zone" : "Your approximate location")
          .font(.footnote)
          .foregroundStyle(.white.opacity(0.8))
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

/// The place in use, drawn no more precisely than it is known.
private struct PlaceMap: View {

  /// Covers the rounding to a tenth of a degree and the reduced accuracy.
  private static let uncertainty: CLLocationDistance = 8_000

  let coordinate: GeographicCoordinate
  let isEstimated: Bool

  var body: some View {
    let center = CLLocationCoordinate2D(
      latitude: coordinate.latitude,
      longitude: coordinate.longitude
    )
    // An estimate only tells the part of the world, so it gets no mark.
    let span = isEstimated ? 40 : 0.25

    Map(
      position: .constant(
        .region(
          MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)
          )
        )
      ),
      interactionModes: []
    ) {
      if !isEstimated {
        MapCircle(center: center, radius: Self.uncertainty)
          .foregroundStyle(.white.opacity(0.25))
          .stroke(.white, lineWidth: 1.5)
      }
    }
    .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
    .accessibilityLabel("Map")
  }
}

#if DEBUG
/// Compares the candidates for the motion of the light.
private struct MotionCandidatePicker: View {

  @AppStorage(SkyLightMotion.storageKey) private var motion = SkyLightMotion.ripples

  var body: some View {
    Picker("Motion", selection: $motion) {
      ForEach(SkyLightMotion.allCases) { motion in
        switch motion {
        case .ripples: Text(verbatim: "A Ripples").tag(motion)
        case .viscous: Text(verbatim: "B Viscous").tag(motion)
        }
      }
    }
    .pickerStyle(.segmented)
  }
}
#endif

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
