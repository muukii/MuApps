//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import SwiftUI
import ToneCurveUI

/// Connects reusable ToneCurveUI touch events to Farg-owned tactile feedback.
///
/// ToneCurveUI stays independent of Core Haptics and Farg app lifecycle. This
/// host view owns one interaction driver and cancels it when the editor leaves
/// the hierarchy so continuous feedback cannot outlive the chart.
struct FargToneCurveEditor: View {

  @Binding var value: IdentifiedToneCurves
  @State private var haptics = FargGestureHaptics()

  var body: some View {
    ToneCurveEditor(
      value: $value,
      onTrackpadEvent: handleTrackpadEvent
    )
    .onDisappear {
      haptics.cancel()
    }
  }

  private func handleTrackpadEvent(_ event: ToneCurveTrackpadEvent) {
    switch event {
    case .touchDown:
      haptics.touchDown()
    case .began:
      haptics.begin()
    case .moved(let speed):
      haptics.update(speed: speed)
    case .ended:
      haptics.end()
    case .cancelled:
      haptics.cancel()
    }
  }
}
