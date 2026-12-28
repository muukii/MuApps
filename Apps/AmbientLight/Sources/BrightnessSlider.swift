import SwiftUI

/// Adjusts the device's screen brightness, by dragging anywhere on a column of glass.
///
/// The level moves by as much as the finger does instead of jumping to it, so
/// touching the column in the dark never flashes the screen.
struct BrightnessSlider: View {

  let screenBrightness: ScreenBrightness
  /// Called on each use with whether the slider is still held.
  let onUse: @MainActor @Sendable (_ isHeld: Bool) -> Void

  /// The level under the finger. While held it leads: the screen reports its
  /// brightness late, and adding to such a report would let the level drift.
  private struct Hold {
    var level: Double
    var translation: CGFloat = 0
  }

  @GestureState private var isHeld = false
  @State private var hold: Hold?

  private var level: Double { hold?.level ?? screenBrightness.level }

  var body: some View {
    GeometryReader { geometry in
      let height = geometry.size.height

      ZStack(alignment: .bottom) {
        Rectangle()
          .fill(.white.opacity(0.45))
          .frame(height: height * level)

        // White on the glass, and dark where the level covers it.
        ZStack(alignment: .bottom) {
          Rectangle()
            .fill(.white)
          Rectangle()
            .fill(Color(white: 0.3))
            .frame(height: min(height * level, 44))
        }
        .frame(width: 44, height: 44)
        .mask {
          Image(systemName: "sun.max")
            .font(.title3)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
      .contentShape(.rect)
      .gesture(
        DragGesture(minimumDistance: 0)
          .updating($isHeld) { _, isHeld, _ in isHeld = true }
          .onChanged { value in
            // Step by step, so turning back at either end answers at once.
            var hold = hold ?? Hold(level: screenBrightness.level)
            let step = value.translation.height - hold.translation
            hold.level = min(max(hold.level - step / height, 0), 1)
            hold.translation = value.translation.height
            self.hold = hold
            guard step != 0 else { return }
            screenBrightness.setLevel(hold.level)
          }
      )
    }
    // The same column as the time ruler at the other edge.
    .frame(width: 44)
    .frame(maxHeight: 380)
    .clipShape(.capsule)
    .glassEffect(.regular.interactive(), in: .capsule)
    .onChange(of: isHeld) {
      // Also reached when the system cancels the drag, which never ends it.
      // The start can arrive after the first moves, which must not be lost.
      if !isHeld { hold = nil }
      onUse(isHeld)
    }
    .sensoryFeedback(trigger: level) { old, new in
      guard isHeld, old != new, new == 0 || new == 1 else { return nil }
      return .impact(weight: .light)
    }
    .accessibilityRepresentation {
      Slider(
        value: Binding(
          get: { screenBrightness.level },
          set: {
            screenBrightness.setLevel($0)
            onUse(false)
          }
        ),
        in: 0...1
      ) {
        Text("Screen Brightness")
      }
      .accessibilityIdentifier("light.screenBrightness")
    }
  }
}

#Preview {
  ZStack(alignment: .leading) {
    LinearGradient(colors: [.purple, .orange], startPoint: .top, endPoint: .bottom)
      .ignoresSafeArea()
    BrightnessSlider(screenBrightness: ScreenBrightness(defaults: .standard)) { _ in }
      .padding(16)
  }
  .preferredColorScheme(.dark)
}
