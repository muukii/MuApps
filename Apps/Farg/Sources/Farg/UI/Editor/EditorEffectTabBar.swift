//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import Foundation
import MuComponents
import SwiftUI

/// Every selectable control destination reachable from the editor's toolbar.
enum EditorEffectTab: Equatable {

  /// Source preparation, including its in-panel CST or Base LUT strategy.
  case input

  /// The optional creative Look LUT evaluated after the selected Input strategy.
  case look

  /// Relative color-temperature and tint correction.
  case whiteBalance

  /// Photographic exposure-value correction.
  case exposure

  /// YRGB Tone Curve authoring controls.
  case toneCurve

  /// Perceptual post-grade corrections for eight fixed color bands.
  case colorMixer

  /// Per-video camera-path stabilization.
  case stabilization

  /// Temporal Optical Flow motion blur.
  case motionBlur

  /// Post-grade film grain.
  case grain
}

/// Keeps effect selection reachable while the active controls scroll above it.
struct EditorEffectTabBar: View {

  @Binding var selection: EditorEffectTab

  var body: some View {

    NavigationToolbar.init(
      usesGlass: true,
      initialStack: [],
      backButtonLabel: {
        Image(systemName: "chevron.backward")
          .padding(12)
      },
      root: { topMenuItems }
    )
    .sensoryFeedback(.impact, trigger: selection)
    .padding(.horizontal, 24)

  }

  private struct Container<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
      self.content = content()
    }

    var body: some View {
      ScrollView(.horizontal) {
        HStack(spacing: 24) {
          content
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
      }
      .fixedSize(horizontal: true, vertical: false)

    }
  }

  @ViewBuilder
  var topMenuItems: some View {

    Container {
      EditorEffectTabBar.EditorEffectTabButton(
        title: "Input",
        systemImage: "camera.aperture",
        accessibilityIdentifier: "editor-effect-tab-input",
        isSelected: isInputSelected
      ) { _ in
        selection = .input
      }

      EditorEffectTabBar.EditorEffectTabButton(
        title: "Look",
        systemImage: "circlebadge.2",
        accessibilityIdentifier: "editor-effect-tab-look",
        isSelected: selection == .look
      ) { _ in
        selection = .look
      }

      EditorEffectTabBar.EditorEffectTabButton(
        title: "Adjust",
        systemImage: "slider.horizontal.3",
        accessibilityIdentifier: "editor-effect-tab-adjust",
        isSelected: isAdjustSelected
      ) { stackedView in

        if isAdjustSelected == false {
          selection = .whiteBalance
        }

        stackedView.wrappedValue.append(
          AnyView(
            AdjustMenu(selection: $selection)
          )
        )
      }

      EditorEffectTabBar.EditorEffectTabButton(
        title: "Effect",
        systemImage: "sparkles",
        accessibilityIdentifier: "editor-effect-tab-effect",
        isSelected: isEffectSelected
      ) { stackedView in

        if isEffectSelected == false {
          selection = .stabilization
        }

        stackedView.wrappedValue.append(
          AnyView(
            EffectMenu(selection: $selection)
          )
        )
      }
    }
  }

  /// Groups all effect controls below the single Effect folder.
  private struct EffectMenu: View {

    @Binding var selection: EditorEffectTab

    var body: some View {
      Container {
        EditorEffectTabBar.EditorEffectTabButton(
          title: "Stabilization",
          systemImage: "viewfinder",
          accessibilityIdentifier: "editor-effect-tab-stabilization",
          isSelected: selection == .stabilization
        ) { _ in
          selection = .stabilization
        }

        EditorEffectTabBar.EditorEffectTabButton(
          title: "Motion Blur",
          systemImage: "app.background.dotted",
          accessibilityIdentifier: "editor-effect-tab-motion-blur",
          isSelected: selection == .motionBlur
        ) { _ in
          selection = .motionBlur
        }

        EditorEffectTabBar.EditorEffectTabButton(
          title: "Grain",
          systemImage: "water.waves",
          accessibilityIdentifier: "editor-effect-tab-grain",
          isSelected: selection == .grain
        ) { _ in
          selection = .grain
        }
      }
    }
  }

  /// Keeps the nested adjustment selection live while NavigationToolbar owns
  /// the type-erased level in its navigation stack.
  private struct AdjustMenu: View {

    @Binding var selection: EditorEffectTab

    var body: some View {
      Container {
        EditorEffectTabBar.EditorEffectTabButton(
          title: "WB",
          systemImage: "thermometer.medium",
          accessibilityIdentifier: "editor-effect-tab-white-balance",
          isSelected: selection == .whiteBalance
        ) { _ in
          selection = .whiteBalance
        }

        EditorEffectTabBar.EditorEffectTabButton(
          title: "Exposure",
          systemImage: "sun.max",
          accessibilityIdentifier: "editor-effect-tab-exposure",
          isSelected: selection == .exposure
        ) { _ in
          selection = .exposure
        }

        EditorEffectTabBar.EditorEffectTabButton(
          title: "Curve",
          systemImage: "alternatingcurrent",
          accessibilityIdentifier: "editor-effect-tab-tone-curve",
          isSelected: selection == .toneCurve
        ) { _ in
          selection = .toneCurve
        }

        EditorEffectTabBar.EditorEffectTabButton(
          title: "Mixer",
          systemImage: "paintpalette",
          accessibilityIdentifier: "editor-effect-tab-color-mixer",
          isSelected: selection == .colorMixer
        ) { _ in
          selection = .colorMixer
        }
      }
    }
  }

  private var isAdjustSelected: Bool {
    switch selection {
    case .whiteBalance, .exposure, .toneCurve, .colorMixer:
      return true
    case .input, .look, .stabilization, .motionBlur, .grain:
      return false
    }
  }

  private var isInputSelected: Bool {
    switch selection {
    case .input:
      return true
    case .look, .whiteBalance, .exposure, .toneCurve, .colorMixer,
      .stabilization, .motionBlur, .grain:
      return false
    }
  }

  private var isEffectSelected: Bool {
    switch selection {
    case .stabilization, .motionBlur, .grain:
      return true
    case .input, .look, .whiteBalance, .exposure, .toneCurve, .colorMixer:
      return false
    }
  }

  /// Represents one accessible destination in the editor's persistent toolbar.
  struct EditorEffectTabButton: View {

    @Environment(\.stackedView) var stackedView

    let title: LocalizedStringResource
    let systemImage: String
    let accessibilityIdentifier: String
    let isSelected: Bool
    let action: @MainActor @Sendable (Binding<[AnyView]>) -> Void

    var body: some View {
      Button(action: {
        action(stackedView)
      }) {
        VStack(spacing: 6) {
          Image(systemName: systemImage)
            .font(.body)
            .frame(
              width: 24,
              height: 24,
              alignment: .center
            )

          Text(title)
            .font(.caption.weight(isSelected ? .semibold : .regular))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(title)
      .foregroundStyle(
        isSelected ? Color.primary : Color.secondary
      )
      .overlay(alignment: .bottom) {
        Circle()
          .fill(.primary)
          .frame(width: 4, height: 4)
          .padding(.bottom, 5)
          .opacity(isSelected ? 1 : 0)
      }
      .accessibilityAddTraits(isSelected ? .isSelected : [])
      .accessibilityIdentifier(accessibilityIdentifier)
    }
  }
}

#Preview {
  @Previewable @State var selection: EditorEffectTab = .look
  EditorEffectTabBar(selection: $selection)
    .padding()
}
