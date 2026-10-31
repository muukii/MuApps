enum PressSource: Sendable, Hashable {
  case touch
  case hardware
}

enum ShutterInput: Sendable, Hashable {
  case press(PressSource)
  case release(PressSource)
  case cancel(PressSource)
  /// VoiceOver, Voice Control, Switch Control, and `Camera.activateShutter()`.
  case activate
}

/// The press state machine as a pure function, unit-tested with literal inputs.
enum ShutterMachine {
  struct State: Sendable, Hashable {
    var owner: PressSource?
  }

  enum Effect: Sendable, Hashable {
    case capturePhoto
  }

  /// Repeating an input is harmless: a release or cancel from a source that doesn't own the press
  /// is ignored. That is what lets the touch path send a cancel after every gesture reset.
  ///
  /// - Parameter canPress: Running, allowed by the scope, and photo readiness is `.ready`.
  ///   Checked when a press begins, never at release, so an accepted press always captures.
  static func reduce(_ state: inout State, _ input: ShutterInput, canPress: Bool) -> Effect? {
    switch input {
    case .press(let source):
      guard state.owner == nil, canPress else { return nil }
      state.owner = source
      return nil
    case .release(let source):
      guard state.owner == source else { return nil }
      state.owner = nil
      return .capturePhoto
    case .cancel(let source):
      guard state.owner == source else { return nil }
      state.owner = nil
      return nil
    case .activate:
      guard state.owner == nil, canPress else { return nil }
      return .capturePhoto
    }
  }
}
