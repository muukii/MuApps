import SwiftUI

/// What a dial look needs: the control, plus whether a finger is scrubbing it.
@dynamicMemberLookup
public struct DialState<Parameter: CameraParameter>: Sendable, Hashable {
  public var control: ManualControl<Parameter>
  /// A drag is in progress. Show a large readout over the preview while it's true.
  public var isScrubbing: Bool

  public init(control: ManualControl<Parameter>, isScrubbing: Bool = false) {
    self.control = control
    self.isScrubbing = isScrubbing
  }

  public subscript<Value>(dynamicMember keyPath: KeyPath<ManualControl<Parameter>, Value>) -> Value {
    control[keyPath: keyPath]
  }
}

/// A headless dial for one manual parameter: a ruler, a wheel, or a knob, drawn by your look.
///
/// It owns what a pro camera dial does and draws nothing:
/// - Dragging along `axis` walks the parameter's stops (third stops for ISO, shutter speed, and
///   bias; the white-balance presets and mired steps for temperature), one stop per
///   `pointsPerStop`, snapping at each. Dragging toward the leading edge (or up) raises the value,
///   the way a ruler slides under a fixed needle. Dragging an automatic control takes it to
///   manual at its current reading, as pro camera apps do.
/// - A selection haptic at each stop it crosses, and none from live readings while automatic.
/// - VoiceOver: one adjustable element whose value is the camera notation ("1/250"); swiping up
///   or down moves one stop.
/// - Inert while `control.isAdjustable` is false (the light meter, an unsupported parameter).
///
/// Two layers, one dial. `Dial(\.exposure.iso)` drives a control of the nearest `.camera`
/// scope's camera; that is what screens use. `Dial($control)` drives any binding and knows
/// nothing about cameras; that is what `#Preview` and tests use with `@State` literals. On a live
/// camera every step is an intent (shown at once, coalesced on the way to the device).
public struct Dial<Parameter: CameraParameter, Content: View>: View {
  private enum Source {
    case camera(ReferenceWritableKeyPath<Camera, ManualControl<Parameter>>)
    case binding(Binding<ManualControl<Parameter>>)
  }

  @Environment(Camera.self) private var camera: Camera?
  private let source: Source
  private let axis: Axis
  private let pointsPerStop: CGFloat
  private let content: (DialState<Parameter>) -> Content
  @GestureState private var isScrubbing = false
  /// The stop the current drag started from, and the stop it last snapped to (the haptic trigger).
  @State private var scrub: (origin: Int, current: Int)?

  /// Drives `keyPath` on the camera of the nearest `.camera` scope.
  public init(
    _ keyPath: ReferenceWritableKeyPath<Camera, ManualControl<Parameter>>,
    axis: Axis = .horizontal,
    pointsPerStop: CGFloat = 12,
    @ViewBuilder content: @escaping (DialState<Parameter>) -> Content
  ) {
    self.source = .camera(keyPath)
    self.axis = axis
    self.pointsPerStop = pointsPerStop
    self.content = content
  }

  /// Drives a binding. No camera involved.
  public init(
    _ control: Binding<ManualControl<Parameter>>,
    axis: Axis = .horizontal,
    pointsPerStop: CGFloat = 12,
    @ViewBuilder content: @escaping (DialState<Parameter>) -> Content
  ) {
    self.source = .binding(control)
    self.axis = axis
    self.pointsPerStop = pointsPerStop
    self.content = content
  }

  /// `nil` for a camera dial outside every scope, which then renders inert.
  private var binding: Binding<ManualControl<Parameter>>? {
    switch source {
    case .binding(let binding):
      return binding
    case .camera(let keyPath):
      guard let camera else { return nil }
      return Binding(get: { camera[keyPath: keyPath] }, set: { camera[keyPath: keyPath] = $0 })
    }
  }

  public var body: some View {
    let control = binding?.wrappedValue
    return content(DialState(control: control ?? Self.placeholder, isScrubbing: isScrubbing))
      .contentShape(.rect)
      .allowsHitTesting(control?.isAdjustable ?? false)
      .gesture(
        DragGesture(minimumDistance: 2)
          .updating($isScrubbing) { _, isScrubbing, _ in isScrubbing = true }
          .onChanged { drag in
            guard let binding else { return }
            let control = binding.wrappedValue
            let stops = control.stops
            guard !stops.isEmpty else { return }
            let origin = scrub?.origin ?? Self.nearestStop(to: control, in: stops)
            let along = axis == .horizontal ? -drag.translation.width : -drag.translation.height
            let index = (origin + Int((along / pointsPerStop).rounded(.towardZero))).clamped(to: 0...(stops.count - 1))
            scrub = (origin, index)
            if stops[index] != control.value {
              binding.wrappedValue.value = stops[index]
            }
          }
          .onEnded { _ in scrub = nil }
      )
      .onChange(of: isScrubbing) { _, isScrubbing in
        // A system cancellation resets the gesture state without `onEnded`; the next drag must
        // not start from this one's origin.
        if !isScrubbing { scrub = nil }
      }
      .sensoryFeedback(.selection, trigger: scrub?.current) { old, new in
        // Only a stop crossed mid-drag, never the drag's start or end.
        old != nil && new != nil && old != new
      }
      .onAppear {
        if binding == nil { reportMissingScope("Dial") }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityValue(Text(control?.formatted() ?? ""))
      .accessibilityAdjustableAction { direction in
        guard let binding else { return }
        let control = binding.wrappedValue
        let stops = control.stops
        guard !stops.isEmpty else { return }
        let current = Self.nearestStop(to: control, in: stops)
        let next: Int =
          switch direction {
          case .increment: current + 1
          case .decrement: current - 1
          @unknown default: current
          }
        guard stops.indices.contains(next) else { return }
        binding.wrappedValue.value = stops[next]
      }
  }

  /// The index of the stop nearest the control's value on its perceptual scale.
  private static func nearestStop(to control: ManualControl<Parameter>, in stops: [Parameter]) -> Int {
    let position = control.position
    return stops.indices.min {
      abs(Parameter.position(of: stops[$0], in: control.range) - position) < abs(Parameter.position(of: stops[$1], in: control.range) - position)
    } ?? 0
  }

  private static var placeholder: ManualControl<Parameter> {
    ManualControl(value: Parameter(0), range: Parameter(0)...Parameter(1), supportsAutomatic: false, availability: .unsupported)
  }
}
