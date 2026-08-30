//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import SwiftUI
import UIKit

/// Bridges a SwiftUI binding to UIKit's thumb-free slider presentation.
///
/// `UISlider` owns the touch interaction and continuous value updates, while
/// SwiftUI continues to own the value and accessibility modifiers at the call
/// site. The coordinator keeps UIKit target-action details out of editor
/// controls that only need a numeric binding.
struct ThumblessSlider: UIViewRepresentable {

  @Binding var value: Double
  let range: ClosedRange<Double>
  let step: Double
  var onEditingChanged: (Bool) -> Void = { _ in }

  func makeCoordinator() -> Coordinator {
    Coordinator(self)
  }

  func makeUIView(context: Context) -> UISlider {
    let slider = UISlider()
    slider.sliderStyle = .thumbless
    slider.minimumValue = Float(range.lowerBound)
    slider.maximumValue = Float(range.upperBound)
    slider.value = Float(quantizedValue)
    slider.isContinuous = true
    slider.addTarget(
      context.coordinator,
      action: #selector(Coordinator.valueChanged(_:)),
      for: .valueChanged
    )
    slider.addTarget(
      context.coordinator,
      action: #selector(Coordinator.editingDidBegin(_:)),
      for: .touchDown
    )
    slider.addTarget(
      context.coordinator,
      action: #selector(Coordinator.editingDidEnd(_:)),
      for: [.touchUpInside, .touchUpOutside, .touchCancel]
    )
    return slider
  }

  func updateUIView(_ slider: UISlider, context: Context) {
    context.coordinator.parent = self
    slider.sliderStyle = .thumbless
    slider.minimumValue = Float(range.lowerBound)
    slider.maximumValue = Float(range.upperBound)
    slider.isEnabled = context.environment.isEnabled

    let nextValue = Float(quantizedValue)
    if abs(slider.value - nextValue) > .ulpOfOne {
      slider.setValue(nextValue, animated: false)
    }
  }

  private var quantizedValue: Double {
    guard step > 0 else { return min(max(value, range.lowerBound), range.upperBound) }
    let stepped = ((value - range.lowerBound) / step).rounded() * step
    return min(max(range.lowerBound + stepped, range.lowerBound), range.upperBound)
  }

  final class Coordinator: NSObject {

    var parent: ThumblessSlider

    init(_ parent: ThumblessSlider) {
      self.parent = parent
    }

    @objc func valueChanged(_ slider: UISlider) {
      let rawValue = Double(slider.value)
      let steppedValue: Double
      if parent.step > 0 {
        steppedValue = ((rawValue - parent.range.lowerBound) / parent.step).rounded()
          * parent.step + parent.range.lowerBound
      } else {
        steppedValue = rawValue
      }
      parent.value = min(max(steppedValue, parent.range.lowerBound), parent.range.upperBound)
    }

    @objc func editingDidBegin(_: UISlider) {
      parent.onEditingChanged(true)
    }

    @objc func editingDidEnd(_: UISlider) {
      parent.onEditingChanged(false)
    }
  }
}
