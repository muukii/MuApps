import SwiftUI

/// Moves the sky to another time, along a ruler of the hours.
///
/// As on iPhone the marks lie at real clock times and pass under a fixed line. The
/// ruler lies on its side here, because a thumb on the remote moves best from left
/// to right.
struct TVTimeRuler: View {

  let clock: SkyClock
  let focus: FocusState<TVControlItem?>.Binding
  /// Called with whether the ruler moves, as for `TVControls`.
  let onUse: @MainActor @Sendable (_ isMoving: Bool) -> Void

  @State private var isFocused = false
  @State private var request = RulerRequest()

  var body: some View {
    // The present moves on while the ruler rests.
    TimelineView(.periodic(from: .now, by: 1)) { _ in
      let skyDate = clock.skyDate()

      VStack(spacing: 24) {
        TVTimeLabel(skyDate: skyDate, present: clock.present())
          .overlay(alignment: .leading) {
            ZStack {
              if clock.isShifted {
                Button("Now", systemImage: "arrow.uturn.backward") {
                  glide(to: 0)
                  // The button leaves once the present is reached.
                  focus.wrappedValue = .ruler
                }
                .focused(focus, equals: .now)
                .buttonStyle(.glass)
                .fixedSize()
                .transition(.opacity)
              }
            }
            // Within the condition the guide is not used, and the button hides the time.
            .alignmentGuide(.leading) { $0[.trailing] + 24 }
          }
          .animation(.smooth(duration: 0.3), value: clock.isShifted)
          .frame(maxWidth: .infinity)
          .focusSection()

        RulerScroller(
          clock: clock,
          request: request,
          onFocusChange: { isFocused = $0 },
          onUse: onUse
        )
        .focused(focus, equals: .ruler)
        .background { TVRulerMarks(skyDate: skyDate) }
        .overlay {
          Capsule()
            .fill(.white)
            .frame(width: 5)
            .padding(.vertical, 12)
            .allowsHitTesting(false)
        }
        .frame(height: 96)
        .clipShape(.capsule)
        .glassEffect(.regular, in: .capsule)
        .overlay {
          Capsule()
            .strokeBorder(.white, lineWidth: 4)
            .opacity(isFocused ? 1 : 0)
        }
        .scaleEffect(isFocused ? 1.02 : 1)
        .animation(.smooth(duration: 0.3), value: isFocused)
        .accessibilityElement()
        .accessibilityLabel("Time of the Sky")
        .accessibilityValue(skyDate.formatted(.dateTime.weekday(.wide).hour().minute()))
        .accessibilityAdjustableAction { direction in
          switch direction {
          case .increment: glide(to: clock.shift + 1_800)
          case .decrement: glide(to: clock.shift - 1_800)
          @unknown default: break
          }
        }
      }
    }
  }

  private func glide(to shift: TimeInterval) {
    request.glide(to: shift)
    onUse(true)
  }
}

/// A shift for the ruler to glide to. Asking for the same one again counts too.
private struct RulerRequest: Equatable {

  private(set) var shift: TimeInterval = 0
  private var count = 0

  mutating func glide(to shift: TimeInterval) {
    self.shift = shift
    count += 1
  }
}

/// Moves the clock as its content scrolls, which nothing is drawn on.
private struct RulerScroller: UIViewRepresentable {

  let clock: SkyClock
  let request: RulerRequest
  let onFocusChange: @MainActor @Sendable (Bool) -> Void
  let onUse: @MainActor @Sendable (_ isMoving: Bool) -> Void

  func makeUIView(context: Context) -> RulerScrollView {
    let view = RulerScrollView(clock: clock)
    update(view)
    context.coordinator.request = request
    return view
  }

  func updateUIView(_ view: RulerScrollView, context: Context) {
    update(view)
    if context.coordinator.request != request {
      context.coordinator.request = request
      view.glide(to: request.shift)
    }
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  final class Coordinator {
    var request = RulerRequest()
  }

  private func update(_ view: RulerScrollView) {
    view.onFocusChange = onFocusChange
    view.onUse = onUse
  }
}

/// A scroll view that a thumb on the remote moves, with the coasting, catching and
/// bouncing of any other. SwiftUI only scrolls to where the focus goes on tvOS.
///
/// The arrows of the remote move it from one quarter of an hour to the next, or on
/// and on while they are held.
private final class RulerScrollView: UIScrollView, UIScrollViewDelegate {

  var onFocusChange: @MainActor @Sendable (Bool) -> Void = { _ in }
  var onUse: @MainActor @Sendable (_ isMoving: Bool) -> Void = { _ in }

  private let clock: SkyClock
  /// Whether a thumb or a glide moves the ruler, or it coasts.
  private var isMoving = false
  /// The offset on its way, while the ruler moves without a thumb.
  private var glide: SpringFollower?
  private var glideDate = Date.now
  private var glideLink: UIUpdateLink?
  private var heldArrow: (direction: RulerScale.StepDirection, date: Date)?

  /// How long an arrow has to be held until the ruler moves on by itself.
  private static let holdDuration = 0.4
  private static let hoursPerSecond = 4.0

  init(clock: SkyClock) {
    self.clock = clock
    super.init(frame: .zero)
    delegate = self
    showsHorizontalScrollIndicator = false
    contentInsetAdjustmentBehavior = .never
    alwaysBounceHorizontal = true
    panGestureRecognizer.allowedTouchTypes = [UITouch.TouchType.indirect.rawValue as NSNumber]
    // Indirect touches bring a second recognizer along, for which an arrow scrolls by
    // half the width, hours at once. Its property is deprecated, but nothing else turns
    // it off.
    directionalPressGestureRecognizer.isEnabled = false

    let link = UIUpdateLink(view: self) { [weak self] _, _ in
      self?.advanceGlide()
    }
    // Otherwise a glide only gets the frames that something else asks for.
    link.requiresContinuousUpdates = true
    link.isEnabled = false
    glideLink = link
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  override func layoutSubviews() {
    super.layoutSubviews()
    let size = CGSize(width: RulerScale.length + bounds.width, height: bounds.height)
    guard contentSize != size else { return }
    contentSize = size
    contentOffset.x = RulerScale.offset(for: clock.shift)
  }

  // MARK: - Focus

  override var canBecomeFocused: Bool { true }

  override func didUpdateFocus(
    in context: UIFocusUpdateContext,
    with coordinator: UIFocusAnimationCoordinator
  ) {
    super.didUpdateFocus(in: context, with: coordinator)
    if !isFocused { heldArrow = nil }
    onFocusChange(isFocused)
    onUse(isMoving)
  }

  // MARK: - Moves without a thumb

  /// Back can take the ruler away on its way. A glide still gets the light where it
  /// was sent, and a ruler that coasts stops where it is.
  override func willMove(toWindow newWindow: UIWindow?) {
    super.willMove(toWindow: newWindow)
    guard newWindow == nil, isMoving else { return }
    if let glide { place(at: glide.target) }
    rest()
  }

  override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    guard let direction = presses.lazy.compactMap(\.type.rulerDirection).first else {
      return super.pressesBegan(presses, with: event)
    }
    // The thumb that clicks also touches the pad. Its pan, or a coast that it catches,
    // would end the glide.
    stopScrollingAndZooming()
    panGestureRecognizer.isEnabled = false
    panGestureRecognizer.isEnabled = true
    heldArrow = (direction, .now)
    // Quick presses add up, seen from where the ruler is going.
    let shift = glide.map { RulerScale.shift(at: $0.target) } ?? clock.shift
    glide(to: RulerScale.step(direction, from: shift, present: clock.present()))
    onUse(true)
  }

  override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    guard presses.contains(where: { $0.type.rulerDirection != nil }) else {
      return super.pressesEnded(presses, with: event)
    }
    heldArrow = nil
  }

  override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
    guard presses.contains(where: { $0.type.rulerDirection != nil }) else {
      return super.pressesCancelled(presses, with: event)
    }
    heldArrow = nil
  }

  func glide(to shift: TimeInterval) {
    var glide = glide ?? SpringFollower(value: contentOffset.x)
    glide.follow(min(max(RulerScale.offset(for: shift), 0), RulerScale.length), at: .now)
    self.glide = glide
    glideDate = .now
    isMoving = true
    glideLink?.isEnabled = true
  }

  private func advanceGlide() {
    guard var glide else { return }
    let now = Date.now
    let elapsedTime = now.timeIntervalSince(glideDate)
    glideDate = now
    if let heldArrow, now.timeIntervalSince(heldArrow.date) > Self.holdDuration {
      let distance = Self.hoursPerSecond * elapsedTime * RulerScale.pointsPerHour
      let target =
        switch heldArrow.direction {
        case .earlier: glide.target - distance
        case .later: glide.target + distance
        }
      glide.follow(min(max(target, 0), RulerScale.length), at: now)
      self.glide = glide
    }
    let offset = glide.value(at: now)
    if heldArrow == nil, abs(offset - glide.target) < 0.5 {
      place(at: glide.target)
      rest()
    } else {
      place(at: offset)
    }
  }

  /// A scroll view rounds its offset to a pixel, which can put the time off by 9
  /// seconds, so the clock takes the exact one.
  private func place(at offset: CGFloat) {
    contentOffset.x = offset
    clock.shift = RulerScale.shift(at: offset)
  }

  private func rest() {
    glide = nil
    glideLink?.isEnabled = false
    isMoving = false
    clock.settle()
    onUse(false)
  }

  // MARK: - UIScrollViewDelegate

  func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
    glide = nil
    glideLink?.isEnabled = false
    isMoving = true
    onUse(true)
  }

  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    // Laying out reports offsets too, which mean nothing.
    guard isMoving, glide == nil else { return }
    clock.shift = RulerScale.shift(at: contentOffset.x)
  }

  func scrollViewWillEndDragging(
    _ scrollView: UIScrollView,
    withVelocity velocity: CGPoint,
    targetContentOffset: UnsafeMutablePointer<CGPoint>
  ) {
    let present = RulerScale.offset(for: 0)
    if abs(targetContentOffset.pointee.x - present) < RulerScale.pointsPerHour / 6 {
      targetContentOffset.pointee.x = present
    }
  }

  func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
    if !decelerate { rest() }
  }

  func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
    rest()
  }
}

extension UIPress.PressType {

  fileprivate var rulerDirection: RulerScale.StepDirection? {
    switch self {
    case .leftArrow: .earlier
    case .rightArrow: .later
    default: nil
    }
  }
}

/// The marks of the ruler around `skyDate`, one for each quarter of an hour.
private struct TVRulerMarks: View {

  let skyDate: Date

  @Environment(\.calendar) private var calendar

  var body: some View {
    Canvas { context, size in
      let secondsPerPoint = 3_600 / Double(RulerScale.pointsPerHour)
      let reach = Double(size.width / 2) * secondsPerPoint
      let quarter = 900.0
      // Every time zone is offset from UTC by whole quarters of an hour.
      var time = ((skyDate.timeIntervalSince1970 - reach) / quarter).rounded(.up) * quarter

      while time <= skyDate.timeIntervalSince1970 + reach {
        let date = Date(timeIntervalSince1970: time)
        let x = size.width / 2 + (time - skyDate.timeIntervalSince1970) / secondsPerPoint
        // Fades toward both ends, where the hours come from and go to.
        let opacity = min(1, 4 * (1 - abs(2 * x / size.width - 1)))

        if calendar.component(.minute, from: date) == 0 {
          context.draw(
            Text(date, format: .dateTime.hour())
              .font(.system(size: 29, weight: .medium))
              .foregroundStyle(.white.opacity(opacity)),
            at: CGPoint(x: x, y: size.height / 2)
          )
        } else {
          context.fill(
            Path(
              roundedRect: CGRect(x: x - 1.5, y: size.height / 2 - 10, width: 3, height: 20),
              cornerRadius: 1.5
            ),
            with: .color(.white.opacity(0.5 * opacity))
          )
        }
        time += quarter
      }
    }
  }
}

/// The time the light shows, with its day when that is not today.
private struct TVTimeLabel: View {

  let skyDate: Date
  let present: Date

  @Environment(\.calendar) private var calendar

  var body: some View {
    HStack(spacing: 16) {
      if let day = calendar.dayName(of: skyDate, present: present) {
        Text(day)
          .foregroundStyle(.secondary)
      }
      Text(skyDate, format: .dateTime.hour().minute())
        .monospacedDigit()
    }
    .font(.title3.weight(.semibold))
    .lineLimit(1)
    .padding(.horizontal, 32)
    .padding(.vertical, 12)
    .glassEffect(.regular, in: .capsule)
    // The ruler already speaks the time.
    .accessibilityHidden(true)
  }
}
