import SwiftUI

enum TimerStyle {

  static let background = Color(red: 5 / 255, green: 5 / 255, blue: 5 / 255)
  static let foreground = Color.white
  static let secondary = Color(red: 180 / 255, green: 184 / 255, blue: 188 / 255)
  static let face = Color(red: 24 / 255, green: 78 / 255, blue: 104 / 255)
  static let track = Color(red: 16 / 255, green: 56 / 255, blue: 77 / 255)
  static let accent = Color(red: 0, green: 217 / 255, blue: 239 / 255)
  static let stop = Color(red: 44 / 255, green: 44 / 255, blue: 46 / 255)

  static let gutter: CGFloat = 24
  static let smallGap: CGFloat = 8
  static let controlGap: CGFloat = 16
  static let sectionGap: CGFloat = 32
  static let verticalInset: CGFloat = 48
  static let maximumWidth: CGFloat = 400
  static let faceRadius: CGFloat = 64
  static let buttonRadius: CGFloat = 24
  static let minimumTarget: CGFloat = 44
  static let buttonHeight: CGFloat = 64
  static let timeSize: CGFloat = 96
  static let dialReferenceSize: CGFloat = 320
  static let ringInset: CGFloat = 40
  static let ringWidth: CGFloat = 24
  static let symbolSize: CGFloat = 40

  static let labelFont = Font.body
  static let actionFont = Font.title2.weight(.medium)
  static let stateMotion = Animation.smooth
  static let pressMotion = Animation.snappy

}

struct TimerButtonStyle: ButtonStyle {

  @Environment(\.accessibilityReduceMotion) private var reducesMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .opacity(configuration.isPressed ? 0.7 : 1)
      .animation(reducesMotion ? nil : TimerStyle.pressMotion, value: configuration.isPressed)
  }

}
