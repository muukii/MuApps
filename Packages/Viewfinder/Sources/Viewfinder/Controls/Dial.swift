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
    // TODO: when control is nil (a camera dial outside every scope), render the content with a
    //   placeholder control marked .unsupported and report the missing scope once.
    return content(DialState(control: control ?? Self.placeholder, isScrubbing: isScrubbing))
      .contentShape(.rect)
      .allowsHitTesting(control?.isAdjustable ?? false)
      .gesture(
        DragGesture(minimumDistance: 2)
          .updating($isScrubbing) { _, isScrubbing, _ in isScrubbing = true }
          .onChanged { drag in
            // TODO: guard let binding.
            //   let stops = binding.wrappedValue.stops
            //   let origin = scrub?.origin ?? index of the stop nearest binding.wrappedValue.value
            //   let along = axis == .horizontal ? -drag.translation.width : -drag.translation.height
            //   let index = clamp(origin + Int((along / pointsPerStop).rounded(.towardZero)), stops.indices)
            //   scrub = (origin, index)
            //   if stops[index] != binding.wrappedValue.value { binding.wrappedValue.value = stops[index] }
            _ = drag
          }
          .onEnded { _ in scrub = nil }
      )
      .sensoryFeedback(.selection, trigger: scrub?.current)
      .accessibilityElement(children: .ignore)
      .accessibilityValue(Text(control?.formatted() ?? ""))
      .accessibilityAdjustableAction { direction in
        // TODO: move the bound value to the next stop above (.increment) or below (.decrement).
        _ = direction
      }
  }

  private static var placeholder: ManualControl<Parameter> {
    ManualControl(value: Parameter(0), range: Parameter(0)...Parameter(1), supportsAutomatic: false, availability: .unsupported)
  }
}
