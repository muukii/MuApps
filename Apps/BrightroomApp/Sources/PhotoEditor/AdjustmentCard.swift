//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomUI
import Foundation
import SwiftUI

/// A section of the inspector: a card whose header expands and collapses it
/// and holds the section's switch, with a context menu that resets the
/// section.
///
/// The card is equatable over its inputs, closures aside, and the inspector
/// uses it with `.equatable()`, so a drag in one card leaves the other cards'
/// bodies alone. A card whose inputs are unchanged keeps its body, closures
/// included, from an earlier update, so its content shows nothing but those
/// inputs, `members` above all, and what a view of its own reads from the
/// model.
struct AdjustmentCard<Content: View>: View, Equatable {

  private let section: AdjustmentSection
  /// The section's members (`AdjustmentSection.members(of:)`): the values the
  /// content shows.
  private let members: ImageEditorFeature
  /// nil hides the switch: the section has nothing to switch.
  private let switchState: AdjustmentSection.SwitchState?
  private let isExpanded: Bool
  private let canReset: Bool
  private let isLoaded: Bool
  private let onToggleExpanded: () -> Void
  private let onSetSwitch: (Bool) -> Void
  private let onReset: () -> Void
  private let content: Content

  @State private var isHovering = false
  @FocusState private var isHeaderFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(
    section: AdjustmentSection,
    members: ImageEditorFeature,
    switchState: AdjustmentSection.SwitchState?,
    isExpanded: Bool,
    canReset: Bool,
    isLoaded: Bool,
    onToggleExpanded: @escaping () -> Void,
    onSetSwitch: @escaping (Bool) -> Void,
    onReset: @escaping () -> Void,
    @ViewBuilder content: () -> Content
  ) {
    self.section = section
    self.members = members
    self.switchState = switchState
    self.isExpanded = isExpanded
    self.canReset = canReset
    self.isLoaded = isLoaded
    self.onToggleExpanded = onToggleExpanded
    self.onSetSwitch = onSetSwitch
    self.onReset = onReset
    self.content = content()
  }

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.section == rhs.section
      && lhs.members == rhs.members
      && lhs.switchState == rhs.switchState
      && lhs.isExpanded == rhs.isExpanded
      && lhs.canReset == rhs.canReset
      && lhs.isLoaded == rhs.isLoaded
  }

  var body: some View {
    GroupBox {
      VStack(alignment: .leading, spacing: 8) {
        header

        if isExpanded {
          VStack(alignment: .leading, spacing: 4) {
            content
          }
          // 13 points from the card's bottom, with the group box's 5.
          .padding(.bottom, 8)
          // A switched-off section shows the values it keeps; editing one
          // switches the section back on.
          .opacity(switchState == .off ? 0.55 : 1)
        }
      }
      // 13 points from the card's sides, with the group box's 5.
      .padding(.horizontal, 8)
    }
    .contextMenu {
      Button(action: onReset) {
        Text("Reset", bundle: #bundle, comment: "Resets adjustments to neutral: all of them, one section's, the color grading, or one color grading wheel's.")
      }
      .disabled(canReset == false || isLoaded == false)
    }
    // VoiceOver names the card by its section, so a row reads in its card:
    // Light's Highlights slider apart from Color's Highlights wheel.
    .accessibilityElement(children: .contain)
    .accessibilityLabel(section.title)
    .accessibilityIdentifier(section.accessibilityIdentifier)
  }

  private var header: some View {
    HStack(spacing: 8) {
      Button {
        withAnimation(expansionAnimation) {
          onToggleExpanded()
        }
      } label: {
        HStack(spacing: 4) {
          Text(section.title)
            .font(.headline)

          // Shown while the pointer is over the header or the keyboard is
          // on its button.
          Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .rotationEffect(.degrees(isExpanded ? 90 : 0))
            .opacity(isHovering || isHeaderFocused ? 1 : 0)
            .accessibilityHidden(true)

          Spacer(minLength: 0)
        }
        // The header's full height is the target.
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .focused($isHeaderFocused)
      .accessibilityAddTraits(.isHeader)
      .accessibilityValue(isExpanded ? Self.expandedValue : Self.collapsedValue)

      if switchState != nil {
        Toggle(section.title, isOn: switchBinding)
          .toggleStyle(.switch)
          .controlSize(.mini)
          .labelsHidden()
          .disabled(isLoaded == false)
      }
    }
    .frame(height: 24)
    .onHover { isHovering = $0 }
  }

  /// On while the section has values. Switching it on expands the card, so
  /// the switch animates as the header does.
  private var switchBinding: Binding<Bool> {
    Binding {
      switchState == .on
    } set: { isOn in
      withAnimation(expansionAnimation) {
        onSetSwitch(isOn)
      }
    }
  }

  /// None under Reduce Motion.
  private var expansionAnimation: Animation? {
    reduceMotion ? nil : .snappy(duration: 0.2)
  }

  private static var expandedValue: String {
    String(localized: "expanded", bundle: #bundle, comment: "What VoiceOver reads for the header of an inspector section, or of the Color Grading group, while it is expanded.")
  }

  private static var collapsedValue: String {
    String(localized: "collapsed", bundle: #bundle, comment: "What VoiceOver reads for the header of an inspector section, or of the Color Grading group, while it is collapsed.")
  }
}

/// A slider of the inspector: its title and value over an `AdjustmentSlider`.
/// VoiceOver reads the slider alone, labelled with the title.
struct AdjustmentRow: View {

  private let title: String
  private let value: Double
  private let range: ClosedRange<Double>
  private let neutralValue: Double
  private let track: AdjustmentSection.Track
  private let unit: AdjustmentSection.Unit
  private let isEnabled: Bool
  private let accessibilityIdentifier: String
  private let onChange: (Double) -> Void
  private let onEnd: (Double) -> Void
  private let onDeferredEnd: () -> Void

  /// The callbacks are the slider's: `onChange` previews a value in
  /// progress, `onEnd` ends an operation with its value, and `onDeferredEnd`
  /// ends a key step that focus or the window left, without a value.
  init(
    title: String,
    value: Double,
    range: ClosedRange<Double>,
    neutralValue: Double,
    track: AdjustmentSection.Track,
    unit: AdjustmentSection.Unit,
    isEnabled: Bool,
    accessibilityIdentifier: String,
    onChange: @escaping (Double) -> Void,
    onEnd: @escaping (Double) -> Void,
    onDeferredEnd: @escaping () -> Void
  ) {
    self.title = title
    self.value = value
    self.range = range
    self.neutralValue = neutralValue
    self.track = track
    self.unit = unit
    self.isEnabled = isEnabled
    self.accessibilityIdentifier = accessibilityIdentifier
    self.onChange = onChange
    self.onEnd = onEnd
    self.onDeferredEnd = onDeferredEnd
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      // Dimmed with a disabled slider, as a system slider's label is.
      HStack {
        Text(title)
          .foregroundStyle(isEnabled ? .primary : .tertiary)

        Spacer()

        Text(unit.text(for: value))
          .monospacedDigit()
          .foregroundStyle(isEnabled ? .secondary : .tertiary)
      }
      .accessibilityHidden(true)

      AdjustmentSlider(
        value: value,
        range: range,
        neutralValue: neutralValue,
        track: track,
        fractionDigits: unit.fractionDigits,
        isEnabled: isEnabled,
        accessibilityLabel: title,
        accessibilityIdentifier: accessibilityIdentifier,
        valueDescription: unit.text(for:),
        onChange: onChange,
        onEnd: onEnd,
        onDeferredEnd: onDeferredEnd
      )
      .controlSize(.mini)
      .frame(height: 20)
    }
    // SwiftUI also sets a hosted control's enabled state from the
    // environment, which would otherwise enable a disabled slider.
    .disabled(isEnabled == false)
  }
}

extension AdjustmentRow {

  /// A row for `axis` of `base`. Its callbacks receive `base` with the axis
  /// set to the slider's value.
  init<Value>(
    axis: AdjustmentSection.Axis<Value>,
    of base: Value,
    isEnabled: Bool,
    accessibilityIdentifier: String,
    onChange: @escaping (Value) -> Void,
    onEnd: @escaping (Value) -> Void,
    onDeferredEnd: @escaping () -> Void
  ) {
    func setting(_ value: Double) -> Value {
      var next = base
      next[keyPath: axis.keyPath] = value
      return next
    }

    self.init(
      title: axis.title,
      value: base[keyPath: axis.keyPath],
      range: axis.range,
      neutralValue: axis.neutralValue,
      track: axis.track,
      unit: axis.unit,
      isEnabled: isEnabled,
      accessibilityIdentifier: accessibilityIdentifier,
      onChange: { onChange(setting($0)) },
      onEnd: { onEnd(setting($0)) },
      onDeferredEnd: onDeferredEnd
    )
  }
}

extension AdjustmentSection.Unit {

  /// A value as the inspector shows it, to `fractionDigits` digits after the
  /// point: "12%", "12" or "2.5°". VoiceOver reads the same text ("12
  /// percent", "2.5 degrees").
  func text(for value: Double) -> String {
    let scale = pow(10, Double(fractionDigits))
    var rounded = (value * scale).rounded() / scale
    if rounded == 0 {
      // A value just under zero rounds to -0, which reads "-0".
      rounded = 0
    }

    switch self {
    case .percent:
      return (rounded / 100).formatted(.percent.precision(.fractionLength(fractionDigits)))
    case .number:
      return rounded.formatted(.number.precision(.fractionLength(fractionDigits)))
    case .degrees:
      return Measurement(value: rounded, unit: UnitAngle.degrees).formatted(
        .measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(fractionDigits)))
      )
    }
  }
}
