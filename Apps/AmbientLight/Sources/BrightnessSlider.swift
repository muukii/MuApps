import SwiftUI

/// Adjusts the device's screen brightness, by dragging anywhere on a column of glass.
///
/// A system slider, turned upright, takes the touches and is not seen. It gives
/// the column the inertia, the feedback and the accessibility of any other slider,
/// and moves the level by as much as the finger does instead of jumping to it.
struct BrightnessSlider: View {

  let screenBrightness: ScreenBrightness
  /// Called on each use with whether the slider is still moving.
  let onUse: @MainActor @Sendable (_ isMoving: Bool) -> Void

  /// The slider's own value while it moves. It leads, because the screen reports
  /// its brightness late and rounded.
  @State private var movingLevel: Double?
  /// How far the finger is past the upper (positive) or lower end, in points.
  @State private var excess: CGFloat = 0

  private var level: Double { movingLevel ?? screenBrightness.level }

  var body: some View {
    GeometryReader { geometry in
      let size = geometry.size
      let stretch = 12 * excess / (abs(excess) + 80)

      BrightnessColumn(level: level, height: size.height)
        .overlay {
          UprightSlider(
            value: Float(level),
            onUse: { newValue, isMoving in
              // Only touching the slider must not take over the device's brightness.
              if newValue != Float(level) {
                screenBrightness.setLevel(Double(newValue))
              }
              movingLevel = isMoving ? Double(newValue) : nil
              onUse(isMoving)
            },
            onPull: { newExcess in
              if newExcess == 0 {
                withAnimation(.snappy) { excess = 0 }
              } else {
                excess = newExcess
              }
            }
          )
        }
        .clipShape(.capsule)
        .glassEffect(.regular.interactive(), in: .capsule)
        // Past either end the column gives way a little, as the system's track does.
        .scaleEffect(
          x: 1 - 0.008 * abs(stretch),
          y: 1 + abs(stretch) / max(size.height, 1),
          anchor: stretch > 0 ? .bottom : .top
        )
    }
    // The same column as the time ruler at the other edge.
    .frame(width: 44)
    .frame(maxHeight: 380)
  }
}

/// The level as a white fill that rises behind a small sun.
private struct BrightnessColumn: View {

  let level: Double
  let height: CGFloat

  var body: some View {
    let filled = height * level

    ZStack(alignment: .bottom) {
      Color.clear

      Rectangle()
        .fill(.white.opacity(0.45))
        .frame(height: filled)

      // White on the glass, and dark where the level covers it.
      ZStack(alignment: .bottom) {
        Rectangle()
          .fill(.white)
        Rectangle()
          .fill(Color(white: 0.3))
          .frame(height: min(filled, 44))
      }
      .frame(width: 44, height: 44)
      .mask {
        Image(systemName: "sun.max")
          .font(.title3)
      }
    }
  }
}

/// An invisible `UISlider` that runs from the bottom up and fills its frame.
///
/// SwiftUI's `Slider`, turned and made transparent, does not reliably get touches.
private struct UprightSlider: UIViewRepresentable {

  let value: Float
  /// Called on each use with the value and whether the slider is still moving,
  /// which includes coasting after the finger has left.
  let onUse: @MainActor (_ value: Float, _ isMoving: Bool) -> Void
  /// Called with the distance of the finger past an end, and 0 once it is back.
  let onPull: @MainActor (_ excess: CGFloat) -> Void

  func makeUIView(context: Context) -> SliderView {
    SliderView()
  }

  func updateUIView(_ view: SliderView, context: Context) {
    view.onUse = onUse
    view.onPull = onPull
    view.show(value)
  }

  final class SliderView: UIView, UIGestureRecognizerDelegate {

    var onUse: (Float, Bool) -> Void = { _, _ in }
    var onPull: (CGFloat) -> Void = { _ in }

    private let slider = UISlider()
    /// Where the level was when the pull began, in points from the lower end.
    private var pullStart: CGFloat = 0
    private var excess: CGFloat = 0 {
      didSet {
        if excess != oldValue { onPull(excess) }
      }
    }

    override init(frame: CGRect) {
      super.init(frame: frame)

      slider.sliderStyle = .thumbless
      slider.minimumTrackTintColor = .clear
      slider.maximumTrackTintColor = .clear
      // Upright, more is always up.
      slider.semanticContentAttribute = .forceLeftToRight
      slider.transform = CGAffineTransform(rotationAngle: -.pi / 2)
      slider.accessibilityLabel = String(localized: "Screen Brightness")
      slider.accessibilityIdentifier = "light.screenBrightness"
      slider.addTarget(
        self,
        action: #selector(sliderUsed),
        for: [.touchDown, .valueChanged, .touchUpInside, .touchUpOutside, .touchCancel]
      )
      addSubview(slider)

      let pull = UIPanGestureRecognizer(target: self, action: #selector(pulled))
      pull.cancelsTouchesInView = false
      pull.delegate = self
      addGestureRecognizer(pull)
    }

    required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      slider.bounds = CGRect(x: 0, y: 0, width: bounds.height, height: bounds.width)
      slider.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    func show(_ value: Float) {
      guard !slider.isTracking, slider.value != value else { return }
      slider.value = value
    }

    @objc private func sliderUsed() {
      onUse(slider.value, slider.isTracking)
    }

    @objc private func pulled(_ pull: UIPanGestureRecognizer) {
      // Measured in the window, which does not stretch with the column.
      let translation = pull.translation(in: nil).y

      switch pull.state {
      case .began:
        pullStart = CGFloat(slider.value) * bounds.height + translation
      case .changed:
        let position = pullStart - translation
        excess = position - min(max(position, 0), bounds.height)
      default:
        excess = 0
      }
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
      true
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
