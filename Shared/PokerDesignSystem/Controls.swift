import SwiftUI

public struct DSButtonStyle: ButtonStyle {
  public enum Kind: Sendable {
    case primary, filled, outline
  }

  @Environment(\.isEnabled) private var isEnabled
  private let kind: Kind
  private let height: CGFloat

  public init(kind: Kind = .primary, height: CGFloat = DS.Size.button) {
    self.kind = kind
    self.height = height
  }

  private var ink: Color {
    switch kind {
    case .primary: Color.ds.textOnLight
    case .filled: Color.ds.textPrimary
    case .outline: Color.ds.textSecondary
    }
  }

  public func makeBody(configuration: Configuration) -> some View {
    let shape = RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
    configuration.label
      .font(.ds.title).monospacedDigit()
      .padding(.vertical, DS.Space.s4)
      .frame(minWidth: DS.Size.minimumTarget, maxWidth: .infinity, minHeight: max(height, DS.Size.minimumTarget))
      .foregroundStyle(ink)
      .background {
        switch kind {
        case .primary: shape.fill(Color.ds.textPrimary)
        case .filled: shape.fill(Color.ds.surface1)
        case .outline: shape.strokeBorder(Color.ds.stroke, lineWidth: DS.Border.control)
        }
      }
      .contentShape(shape)
      .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : DS.Opacity.cardDim)
  }
}

public struct TickSlider: View {
  @Binding private var value: Int
  private let range: ClosedRange<Int>
  private let label: String

  public init(_ label: String, value: Binding<Int>, in range: ClosedRange<Int>) {
    self.label = label
    _value = value
    self.range = range
  }

  public var body: some View {
    let lower = Double(range.lowerBound)
    let upper = Double(range.upperBound)
    let selection = Binding<Double>(
      get: { Double(value) },
      set: { newValue in
        let step = Int(newValue.rounded())
        if step != value {
          value = step
        }
      }
    )

    Slider(value: selection, in: lower...max(lower + 1, upper), step: 1) {
      Text(label)
    }
    .labelsHidden()
    .tint(Color.ds.textPrimary)
    .frame(minHeight: DS.Size.minimumTarget)
    .disabled(lower == upper)
    .accessibilityValue(String(value))
  }
}
