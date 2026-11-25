//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import BrightroomUI
import SwiftUI

/// The editor's inspector: a card for each adjustment section, and a footer
/// that resets them.
///
/// The column reads the displayed feature and hands each card its section's
/// members and state; cards read nothing from the model, so a drag
/// re-evaluates the column and the dragged card alone. The one exception is
/// White Balance's gray point, a row that reads the gray point's state in a
/// view of its own. Controls preview their values with
/// `PhotoEditorModel.preview(_:in:)` and end each operation with
/// `commit(_:to:)`, or, at a deferred end (focus or the window left a key
/// step, or a grading wheel's drag ended without its end), with
/// `endOperation(_:in:)`.
///
/// Crop mode replaces the inspector with the crop panel, so the column keeps
/// its scroll offset, and the Color Grading card its layout, in the model
/// (`adjustmentsScrollOffset`, `colorGradingMode`), and the inspector built
/// afterwards starts from them.
struct AdjustmentInspector: View {

  /// The binding of the inspector's latest update. The controls' closures
  /// read it when they run, because a card whose inputs are unchanged keeps
  /// the closures of an earlier update, and the window may have bound another
  /// document of the same image since.
  private final class DocumentBinding {

    var current: Binding<ImageEditorDocument>

    init(_ current: Binding<ImageEditorDocument>) {
      self.current = current
    }
  }

  private let model: PhotoEditorModel
  @Binding private var document: ImageEditorDocument
  @State private var documentBinding: DocumentBinding
  /// Where the column is scrolled. It starts where the model says the
  /// inspector before it was scrolled.
  @State private var scrollPosition: ScrollPosition
  private let isLoaded: Bool

  /// The controls are disabled until `isLoaded`.
  init(
    model: PhotoEditorModel,
    document: Binding<ImageEditorDocument>,
    isLoaded: Bool
  ) {
    self.model = model
    self._document = document
    self._documentBinding = State(initialValue: DocumentBinding(document))
    self._scrollPosition = State(initialValue: ScrollPosition(y: model.adjustmentsScrollOffset))
    self.isLoaded = isLoaded
  }

  var body: some View {
    // Each update hands the controls' closures the current binding.
    let _ = documentBinding.current = $document

    VStack(spacing: 0) {
      ScrollView {
        VStack(spacing: 8) {
          ForEach(AdjustmentSection.allCases) { section in
            card(for: section)
          }
        }
        .padding(12)
      }
      .scrollPosition($scrollPosition)
      .onScrollGeometryChange(for: CGFloat.self) { geometry in
        geometry.contentOffset.y + geometry.contentInsets.top
      } action: { _, offset in
        model.adjustmentsScrollOffset = offset
      }

      Divider()

      footer
    }
  }

  private func card(for section: AdjustmentSection) -> some View {
    let members = section.members(of: model.shownFeature(for: section, in: document))
    let canReset = model.canReset(section, in: document)

    return AdjustmentCard(
      section: section,
      members: members,
      switchState: model.switchState(of: section, in: document),
      isExpanded: model.expandedSections.contains(section),
      canReset: canReset,
      isLoaded: isLoaded,
      onToggleExpanded: { model.toggleExpansion(of: section) },
      onSetSwitch: { model.setSection(section, isOn: $0, in: documentBinding.current) },
      onReset: { model.resetSection(section, in: documentBinding.current) }
    ) {
      content(of: section, members: members, canReset: canReset)
    }
    .equatable()
  }

  @ViewBuilder
  private func content(
    of section: AdjustmentSection,
    members: ImageEditorFeature,
    canReset: Bool
  ) -> some View {
    switch section.content {
    case .adjustments(let rows):
      if section == .whiteBalance {
        GrayPointRow(model: model, isEnabled: isLoaded)
      }

      ForEach(rows) { row in
        adjustmentRow(row, members: members)
      }
    case .colorGrading:
      ColorGradingCard(
        grading: members.effects.colorGrading ?? .init(),
        mode: model.colorGradingMode,
        canReset: canReset,
        isLoaded: isLoaded,
        onModeChange: { model.colorGradingMode = $0 },
        onChange: { model.preview(.colorGrading($0), in: documentBinding.current) },
        onEnd: { model.commit(.colorGrading($0), to: documentBinding.current) },
        onDeferredEnd: { model.endOperation(.colorGrading, in: documentBinding.current) },
        onReset: { model.resetSection(.colorGrading, in: documentBinding.current) }
      )
    case .grain:
      grainRows(members.effects.grain ?? .init(amount: 0))
    }
  }

  @ViewBuilder
  private func adjustmentRow(
    _ row: AdjustmentSection.Row,
    members: ImageEditorFeature
  ) -> some View {
    let parameter = row.parameter
    if let range = parameter.sliderRange {
      AdjustmentRow(
        title: row.title,
        value: parameter.sliderValue(in: members),
        range: range,
        neutralValue: 0,
        track: row.track,
        unit: row.unit,
        isEnabled: isLoaded,
        accessibilityIdentifier: parameter.accessibilityIdentifier,
        onChange: { model.preview(.slider(parameter, $0), in: documentBinding.current) },
        onEnd: { model.commit(.slider(parameter, $0), to: documentBinding.current) },
        onDeferredEnd: { model.endOperation(.slider(parameter), in: documentBinding.current) }
      )
    }
  }

  private func grainRows(_ grain: GrainFeature.CameraRaw) -> some View {
    ForEach(AdjustmentSection.grainAxes) { axis in
      AdjustmentRow(
        axis: axis,
        of: grain,
        // Size and roughness change nothing without an amount.
        isEnabled: isLoaded && (axis.keyPath == \.amount || grain.amount > 0),
        accessibilityIdentifier: "image-editor.grain.\(axis.id)",
        onChange: { model.preview(.grain($0), in: documentBinding.current) },
        onEnd: { model.commit(.grain($0), to: documentBinding.current) },
        onDeferredEnd: { model.endOperation(.grain, in: documentBinding.current) }
      )
    }
  }

  private var footer: some View {
    HStack(spacing: 8) {
      Button {
        model.resetAdjustments(in: documentBinding.current)
      } label: {
        Text("Reset", bundle: #bundle, comment: "Resets adjustments to neutral: all of them, one section's, or one color grading wheel's.")
          .frame(maxWidth: .infinity)
      }

      // The section names stand under a "Reset" header, so no string is
      // composed from a reset title and a section name.
      Menu {
        Section {
          ForEach(AdjustmentSection.allCases) { section in
            Button(section.title) {
              model.resetSection(section, in: documentBinding.current)
            }
            .disabled(isLoaded == false || model.canReset(section, in: document) == false)
          }
        } header: {
          Text("Reset", bundle: #bundle, comment: "Resets adjustments to neutral: all of them, one section's, or one color grading wheel's.")
        }
      } label: {
        Label {
          Text("Reset Section", bundle: #bundle, comment: "The menu that resets one section of the adjustments: beside the inspector's Reset button, and in the Image menu.")
        } icon: {
          Image(systemName: "ellipsis.circle")
        }
      }
      .labelStyle(.iconOnly)
      .menuStyle(.button)
      .buttonStyle(.borderless)
      .menuIndicator(.hidden)
      .fixedSize()
      .help(String(localized: "Reset Section", bundle: #bundle, comment: "The menu that resets one section of the adjustments: beside the inspector's Reset button, and in the Image menu."))
    }
    // A section can be reset exactly when Reset has something to reset, so
    // the button and the menu are enabled together.
    .disabled(isLoaded == false || model.canResetAdjustments(in: document) == false)
    .padding(12)
  }
}

extension AdjustmentInspector {

  /// White Balance's gray point: an eyedropper that is on while the gray
  /// point is, when a click on the image sets the white balance that makes
  /// that area neutral.
  ///
  /// It reads the gray point's state itself, so it follows it although the
  /// card around it compares only its members.
  private struct GrayPointRow: View {

    let model: PhotoEditorModel
    let isEnabled: Bool

    var body: some View {
      let isSampling = model.grayPointSampling != .off

      HStack {
        Text("Gray Point", bundle: #bundle, comment: "White Balance's eyedropper, which sets the white balance from a neutral area the user clicks in the photo: its row in the inspector, and the Image menu item that turns it on and off.")
          .foregroundStyle(isEnabled ? .primary : .tertiary)
          .accessibilityHidden(true)

        Spacer()

        Toggle(isOn: Binding { isSampling } set: { setSampling($0) }) {
          Label {
            Text("Gray Point", bundle: #bundle, comment: "White Balance's eyedropper, which sets the white balance from a neutral area the user clicks in the photo: its row in the inspector, and the Image menu item that turns it on and off.")
          } icon: {
            Image(systemName: "eyedropper")
          }
        }
        .toggleStyle(.button)
        .labelStyle(.iconOnly)
        .controlSize(.small)
        .help(String(localized: "Click a neutral gray area in the photo", bundle: #bundle, comment: "Tells the user to click a neutral area while the gray point waits for a click: the eyedropper's tooltip, the badge over the photo and its VoiceOver announcement."))
        .accessibilityIdentifier("image-editor.adjust.grayPoint")
      }
      // A slider row below it starts with its title, so the gap keeps the
      // rows' rhythm.
      .padding(.bottom, 8)
      .disabled(isEnabled == false)
    }

    private func setSampling(_ isSampling: Bool) {
      if isSampling {
        model.beginGrayPointSampling()
      } else {
        model.cancelGrayPointSampling()
      }
    }
  }
}
