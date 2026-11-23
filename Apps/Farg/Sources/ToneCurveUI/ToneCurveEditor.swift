//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomParametric
import MuDesignSystem
import SwiftUI
import UIKit

/// A reusable YRGB tone curve authoring surface.
///
/// The editor owns only interaction state such as the selected channel and
/// point. Authored curves and their point identities flow through the
/// supplied binding. It does not apply those values to an image or prescribe
/// any rendering semantics.
public struct ToneCurveEditor: View {

  @Binding private var value: IdentifiedToneCurves
  private let onTrackpadEvent: @MainActor @Sendable (ToneCurveTrackpadEvent) -> Void
  @State private var selectedChannel: ToneCurveFeature.Channel = .y
  @State private var selectedPointID: ToneCurvePointID? = .blackEndpoint
  @State private var isGanged = true

  /// Creates an editor for bound YRGB curves and optional trackpad feedback.
  public init(
    value: Binding<IdentifiedToneCurves>,
    onTrackpadEvent: @escaping @MainActor @Sendable (ToneCurveTrackpadEvent) -> Void = { _ in }
  ) {
    _value = value
    self.onTrackpadEvent = onTrackpadEvent
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      ToneCurveEditorHeader(
        channel: selectedChannel,
        isGanged: isGanged,
        isResetDisabled: isGanged ? value.curves.isDefault : value[selectedChannel].isDefault,
        onReset: resetSelectedChannel
      )

      Grid {
        GridRow {
          ToneCurveChannelEditor(
            channel: selectedChannel,
            value: $value,
            selectedPointID: $selectedPointID,
            isGanged: isGanged,
            onTrackpadEvent: onTrackpadEvent
          )
          .id(selectedChannel)

          ToneCurveChannelPicker(
            selection: $selectedChannel,
            isGanged: $isGanged
          )
          .padding(.horizontal, 8)
          .fixedSize(horizontal: true, vertical: false)
        }
        GridRow {
          ToneCurveAxisLabels()
          EmptyView()
        }
      }

      ToneCurveGestureGuide(
        channel: selectedChannel,
        isGanged: isGanged
      )
      .frame(maxWidth: 300)
    }
    .sensoryFeedback(.impact, trigger: selectedPointID)
    .onChange(of: selectedChannel) {
      selectedPointID = .blackEndpoint
    }
  }

  private func resetSelectedChannel() {
    withAnimation(.snappy) {
      ToneCurveGangEditing.reset(
        &value,
        activeChannel: selectedChannel,
        isGanged: isGanged
      )
      selectedPointID = .blackEndpoint
    }
  }
}

/// Keeps channel identity and reset adjacent to the authored value.
private struct ToneCurveEditorHeader: View {

  let channel: ToneCurveFeature.Channel
  let isGanged: Bool
  let isResetDisabled: Bool
  let onReset: @MainActor @Sendable () -> Void

  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 3) {
        Text(
          "Tone Curve",
          bundle: #bundle,
          comment: "Heading for the YRGB tone curve editor."
        )
        .font(.caption.weight(.semibold))
        .tracking(0.8)
        .foregroundStyle(.secondary)

        Text(
          "YRGB",
          bundle: #bundle,
          comment: "Identifies the tone curve editor's four available channels."
        )
        .font(.caption2)
        .foregroundStyle(.secondary)
      }

      Spacer(minLength: 12)

      Button(action: onReset) {
        HStack(spacing: 4) {
          Text(
            "Reset",
            bundle: #bundle,
            comment: "Restores the linked or active tone curve channels."
          )
          Text(verbatim: isGanged ? "YRGB" : channel.shortName)
        }
      }
      .font(.caption)
      .disabled(isResetDisabled)
      .accessibilityIdentifier("tone-curve-reset")
    }
  }
}

/// Chooses one independently authored YRGB channel.
private struct ToneCurveChannelPicker: View {

  @Binding var selection: ToneCurveFeature.Channel
  @Binding var isGanged: Bool

  var body: some View {
    VStack(spacing: 6) {
      Button {
        isGanged.toggle()
      } label: {
        Image(systemName: "link")
          .font(.caption.weight(.semibold))
          .foregroundStyle(isGanged ? MuColors.primary : Color.secondary)
          .frame(width: 28, height: 28)
          .background(
            isGanged
              ? MuColors.primary.opacity(0.16)
              : Color.primary.opacity(0.05),
            in: Circle()
          )
          .overlay {
            Circle()
              .stroke(
                isGanged
                  ? MuColors.primary.opacity(0.65)
                  : Color.secondary.opacity(0.22),
                lineWidth: 1
              )
          }
          .frame(width: 32, height: 32)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(
        Text(
          "Link YRGB curves",
          bundle: #bundle,
          comment: "Label for the tone curve Gang mode toggle."
        )
      )
      .accessibilityValue(
        isGanged
          ? Text(
            "On",
            bundle: #bundle,
            comment: "The YRGB tone curve link is enabled."
          )
          : Text(
            "Off",
            bundle: #bundle,
            comment: "The YRGB tone curve link is disabled."
          )
      )
      .accessibilityHint(
        Text(
          "When on, point edits apply to Y, Red, Green, and Blue together.",
          bundle: #bundle,
          comment: "Explains the linked YRGB tone curve editing mode."
        )
      )
      .accessibilityIdentifier("tone-curve-gang")

      ForEach(ToneCurveFeature.Channel.allCases) { channel in
        Button {
          selection = channel
        } label: {
          Circle()
            .strokeBorder(
              style: .init(
                lineWidth: 8,
                lineCap: .round,
                lineJoin: .round
              )
            )
            .foregroundStyle(
              { () -> Color in
                switch channel {
                case .y:
                  return Color(
                    light: .black,
                    dark: .white
                  )
                case .red:
                  return .red
                case .blue:
                  return .blue
                case .green:
                  return .green
                }
              }()
            )
            .opacity(channel == selection ? 1 : 0.3)
            .frame(
              width: 24,
              height: 24
            )
            .frame(width: 32, height: 32)
        }
        .accessibilityLabel(Text(verbatim: "\(channel.accessibilityName) curve"))
        .accessibilityAddTraits(channel == selection ? .isSelected : [])
        .accessibilityIdentifier("tone-curve-channel-\(channel.identifierComponent)")
      }
    }
    .sensoryFeedback(.impact, trigger: selection)
    .sensoryFeedback(.selection, trigger: isGanged)
  }

}

/// Composes the direct-manipulation graph for one selected channel.
private struct ToneCurveChannelEditor: View {

  let channel: ToneCurveFeature.Channel
  @Binding var value: IdentifiedToneCurves
  @Binding var selectedPointID: ToneCurvePointID?
  let isGanged: Bool
  let onTrackpadEvent: @MainActor @Sendable (ToneCurveTrackpadEvent) -> Void

  private var curve: ToneCurve {
    value[channel]
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(spacing: 8) {
        ToneCurvePlot(
          value: $value,
          activeChannel: channel,
          selectedPointID: $selectedPointID,
          tint: channel.tint,
          isGanged: isGanged,
          onTrackpadEvent: onTrackpadEvent,
          onDeletePoint: deletePoint
        )
      }
      .frame(maxWidth: .infinity)
    }
    .sensoryFeedback(
      .impact(weight: .light, intensity: 0.5),
      trigger: curve.points
    )
    .onChange(of: value.pointIDs(in: channel)) { _, pointIDs in
      guard let selectedPointID,
        pointIDs.contains(selectedPointID)
      else {
        self.selectedPointID = .blackEndpoint
        return
      }
    }
  }

  private func deletePoint(_ pointID: ToneCurvePointID) {
    guard let index = value.index(of: pointID, in: channel) else {
      return
    }
    let wasSelected = selectedPointID == pointID

    withAnimation(.snappy) {
      guard
        ToneCurveGangEditing.removePoint(
          from: &value,
          activeChannel: channel,
          pointID: pointID,
          isGanged: isGanged
        )
      else {
        return
      }
      if wasSelected {
        let remainingPointIDs = value.pointIDs(in: channel)
        let replacementIndex = min(index, remainingPointIDs.count - 1)
        selectedPointID = remainingPointIDs[replacementIndex]
      }
    }
  }

}

/// Uses the entire chart as a relative trackpad for the selected point.
private struct ToneCurvePlot: View {

  private static let plotInset: CGFloat = 18

  @Binding var value: IdentifiedToneCurves
  let activeChannel: ToneCurveFeature.Channel
  @Binding var selectedPointID: ToneCurvePointID?
  let tint: Color
  let isGanged: Bool
  let onTrackpadEvent: @MainActor @Sendable (ToneCurveTrackpadEvent) -> Void
  let onDeletePoint: @MainActor @Sendable (ToneCurvePointID) -> Void

  @State private var gangDrag: ToneCurveGangDrag?

  private var curve: ToneCurve {
    value[activeChannel]
  }

  var body: some View {
    GeometryReader { geometry in
      let plotRect = Self.plotRect(in: geometry.size)

      ZStack {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
          .fill(Color.primary.opacity(0.035))

        ToneCurveCanvas(
          curves: value.curves,
          activeChannel: activeChannel,
          plotRect: plotRect
        )

        ToneCurveLineInsertionTarget(
          curve: curve,
          plotRect: plotRect,
          isEnabled: ToneCurveGangEditing.canInsertPoint(
            in: value,
            activeChannel: activeChannel,
            isGanged: isGanged
          ),
          onInsert: { location in
            insertPoint(at: location, plotRect: plotRect)
          }
        )

        ForEach(
          value.identifiedPoints(in: activeChannel).enumerated(),
          id: \.element.id
        ) { index, identifiedPoint in
          let pointID = identifiedPoint.id
          ToneCurvePointHandle(
            accessibilityOrdinal: index + 1,
            pointID: pointID,
            point: identifiedPoint.point,
            isSelected: pointID == selectedPointID,
            tint: tint,
            onSelect: { selectedPointID = pointID },
            onOffset: { inputDelta, outputDelta in
              selectedPointID = pointID
              ToneCurveGangEditing.offsetPoint(
                in: &value,
                activeChannel: activeChannel,
                pointID: pointID,
                inputDelta: inputDelta,
                outputDelta: outputDelta,
                isGanged: isGanged
              )
            },
            onDelete: { onDeletePoint(pointID) }
          )
          .position(Self.position(for: identifiedPoint.point, in: plotRect))
        }
      }
      .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
      // A minimum distance preserves point taps. Once the drag wins, its high
      // priority intentionally keeps the enclosing controls ScrollView still.
      .highPriorityGesture(
        DragGesture(minimumDistance: ToneCurveTrackpadTouchTracker.movementThreshold)
          .onChanged { gesture in
            moveSelectedPoint(
              translation: gesture.translation,
              plotSize: plotRect.size
            )
          }
          .onEnded { _ in
            gangDrag = nil
          }
      )
      .gesture(
        ToneCurveTrackpadGesture(onEvent: onTrackpadEvent)
      )
      .overlay {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
          .stroke(Color.secondary.opacity(0.22), lineWidth: 1)
          .allowsHitTesting(false)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(
      Text(
        "Tone curve trackpad",
        bundle: #bundle,
        comment: "Accessibility label for the relative tone curve drag surface."
      )
    )
    .accessibilityHint(
      Text(
        "Tap a point to select it. Drag anywhere to move its Input and Output precisely, or touch and hold the active curve to add a point.",
        bundle: #bundle,
        comment:
          "Explains selection, relative dragging, and line insertion in the tone curve chart."
      )
    )
    .accessibilityIdentifier("tone-curve-graph")
  }

  private func moveSelectedPoint(
    translation: CGSize,
    plotSize: CGSize
  ) {
    guard let activeDrag = gangDrag else {
      guard let selectedPointID else { return }
      gangDrag = ToneCurveGangDrag(
        value: value,
        activeChannel: activeChannel,
        pointID: selectedPointID,
        isGanged: isGanged,
        recognitionTranslation: translation
      )
      // The first callback establishes where tracking begins. Its touch-down-
      // based translation includes minimumDistance and must not edit the curve.
      return
    }

    activeDrag.movePoint(
      in: &value,
      translation: translation,
      plotSize: plotSize
    )
  }

  private func insertPoint(
    at location: CGPoint,
    plotRect: CGRect
  ) {
    let insertion = ToneCurveLineInsertion(
      location: location,
      curve: curve,
      plotRect: plotRect
    )

    withAnimation(.snappy) {
      selectedPointID =
        ToneCurveGangEditing.insertPoint(
          in: &value,
          activeChannel: activeChannel,
          input: insertion.input,
          isGanged: isGanged
        ) ?? selectedPointID
    }
  }

  private static func plotRect(in size: CGSize) -> CGRect {
    CGRect(
      x: plotInset,
      y: plotInset,
      width: max(size.width - plotInset * 2, 1),
      height: max(size.height - plotInset * 2, 1)
    )
  }

  private static func position(
    for point: ToneCurve.Point,
    in plotRect: CGRect
  ) -> CGPoint {
    CGPoint(
      x: plotRect.minX + plotRect.width * CGFloat(point.input),
      y: plotRect.maxY - plotRect.height * CGFloat(point.output)
    )
  }
}

/// Gives the active curve a generous stationary-press corridor.
private struct ToneCurveLineInsertionTarget: View {

  let curve: ToneCurve
  let plotRect: CGRect
  let isEnabled: Bool
  let onInsert: @MainActor @Sendable (CGPoint) -> Void

  var body: some View {
    Color.clear
      .contentShape(
        ToneCurvePlotPath.authoredPath(curve: curve, plotRect: plotRect)
          .strokedPath(StrokeStyle(lineWidth: 32, lineCap: .round))
      )
      .gesture(
        ToneCurveLineLongPressGesture(onRecognized: onInsert)
      )
      .allowsHitTesting(isEnabled)
      .accessibilityHidden(true)
  }
}

/// Renders the grid, neutral reference, and shape-preserving preview spline.
private struct ToneCurveCanvas: View {

  let curves: ToneCurveFeature.Curves
  let activeChannel: ToneCurveFeature.Channel
  let plotRect: CGRect

  var body: some View {
    Canvas { context, _ in
      for division in 1..<4 {
        let progress = CGFloat(division) / 4
        let x = plotRect.minX + plotRect.width * progress
        let y = plotRect.minY + plotRect.height * progress

        var vertical = Path()
        vertical.move(to: CGPoint(x: x, y: plotRect.minY))
        vertical.addLine(to: CGPoint(x: x, y: plotRect.maxY))
        context.stroke(
          vertical,
          with: .color(Color.primary.opacity(0.08)),
          lineWidth: 1
        )

        var horizontal = Path()
        horizontal.move(to: CGPoint(x: plotRect.minX, y: y))
        horizontal.addLine(to: CGPoint(x: plotRect.maxX, y: y))
        context.stroke(
          horizontal,
          with: .color(Color.primary.opacity(0.08)),
          lineWidth: 1
        )
      }

      var neutralReference = Path()
      neutralReference.move(to: CGPoint(x: plotRect.minX, y: plotRect.maxY))
      neutralReference.addLine(to: CGPoint(x: plotRect.maxX, y: plotRect.minY))
      context.stroke(
        neutralReference,
        with: .color(Color.primary.opacity(0.24)),
        style: StrokeStyle(lineWidth: 1, dash: [4, 4])
      )

      for channel in ToneCurveFeature.Channel.allCases where channel != activeChannel {
        context.stroke(
          ToneCurvePlotPath.path(
            curve: curves[channel],
            plotRect: plotRect
          ),
          with: .color(channel.tint.opacity(0.5)),
          style: StrokeStyle(
            lineWidth: 2,
            lineCap: .round,
            lineJoin: .round
          )
        )
      }

      context.stroke(
        ToneCurvePlotPath.path(
          curve: curves[activeChannel],
          plotRect: plotRect
        ),
        with: .color(activeChannel.tint),
        style: StrokeStyle(
          lineWidth: 3,
          lineCap: .round,
          lineJoin: .round
        )
      )
    }
    .allowsHitTesting(false)
  }
}

/// Builds the same shape-preserving path for drawing and insertion hit tests.
struct ToneCurvePlotPath {

  static func path(
    curve: ToneCurve,
    plotRect: CGRect
  ) -> Path {
    let evaluator = ToneCurveEvaluator(curve: curve)
    guard let firstSegment = evaluator.segments.first,
      let lastSegment = evaluator.segments.last
    else {
      return Path()
    }

    var path = Path()
    path.move(
      to: position(
        input: ToneCurve.normalizedRange.lowerBound,
        output: evaluator.output(at: ToneCurve.normalizedRange.lowerBound),
        in: plotRect
      )
    )
    if firstSegment.start.input > ToneCurve.normalizedRange.lowerBound {
      path.addLine(to: position(for: firstSegment.start, in: plotRect))
    }

    for segment in evaluator.segments {
      path.addCurve(
        to: position(for: segment.end, in: plotRect),
        control1: position(for: segment.firstControl, in: plotRect),
        control2: position(for: segment.secondControl, in: plotRect)
      )
    }
    if lastSegment.end.input < ToneCurve.normalizedRange.upperBound {
      path.addLine(
        to: position(
          input: ToneCurve.normalizedRange.upperBound,
          output: evaluator.output(at: ToneCurve.normalizedRange.upperBound),
          in: plotRect
        )
      )
    }
    return path
  }

  /// Covers only authored spline segments so a hold on an extrapolated edge
  /// does not promise an insertion outside the endpoint identities.
  static func authoredPath(
    curve: ToneCurve,
    plotRect: CGRect
  ) -> Path {
    let evaluator = ToneCurveEvaluator(curve: curve)
    guard let firstSegment = evaluator.segments.first else { return Path() }

    var path = Path()
    path.move(to: position(for: firstSegment.start, in: plotRect))
    for segment in evaluator.segments {
      path.addCurve(
        to: position(for: segment.end, in: plotRect),
        control1: position(for: segment.firstControl, in: plotRect),
        control2: position(for: segment.secondControl, in: plotRect)
      )
    }
    return path
  }

  private static func position(
    for coordinate: ToneCurveEvaluator.Coordinate,
    in plotRect: CGRect
  ) -> CGPoint {
    position(
      input: coordinate.input,
      output: coordinate.output,
      in: plotRect
    )
  }

  private static func position(
    input: Double,
    output: Double,
    in plotRect: CGRect
  ) -> CGPoint {
    CGPoint(
      x: plotRect.minX + plotRect.width * CGFloat(input),
      y: plotRect.maxY - plotRect.height * CGFloat(output)
    )
  }
}

/// Shows a compact point dot inside a 44-point selection target.
private struct ToneCurvePointHandle: View {

  let accessibilityOrdinal: Int
  let pointID: ToneCurvePointID
  let point: ToneCurve.Point
  let isSelected: Bool
  let tint: Color
  let onSelect: @MainActor @Sendable () -> Void
  let onOffset: @MainActor @Sendable (Double, Double) -> Void
  let onDelete: @MainActor @Sendable () -> Void

  var body: some View {
    Group {
      if pointID.isEndpoint {
        ToneCurvePointHandleButton(
          isSelected: isSelected,
          tint: tint,
          onSelect: onSelect
        )
      } else {
        ToneCurvePointHandleButton(
          isSelected: isSelected,
          tint: tint,
          onSelect: onSelect
        )
        .contextMenu {
          Button(role: .destructive, action: onDelete) {
            Label {
              Text(
                "Delete Point",
                bundle: #bundle,
                comment: "Deletes an interior point from its context menu."
              )
            } icon: {
              Image(systemName: "trash")
            }
          }
          .accessibilityIdentifier(
            "tone-curve-delete-context-\(pointID.accessibilityIdentifierComponent)"
          )
        }
      }
    }
    .accessibilityLabel(
      Text(
        "Point \(accessibilityOrdinal)",
        bundle: #bundle,
        comment: "Label for an ordered tone curve control point."
      )
    )
    .accessibilityValue(
      Text(
        "Input \(point.input, format: .percent.precision(.fractionLength(0))), output \(point.output, format: .percent.precision(.fractionLength(0)))",
        bundle: #bundle,
        comment: "Normalized input and output values for a tone curve point."
      )
    )
    .accessibilityHint(accessibilityHint)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityAdjustableAction { direction in
      switch direction {
      case .increment:
        onOffset(0, ToneCurve.fineCoordinateStep)
      case .decrement:
        onOffset(0, -ToneCurve.fineCoordinateStep)
      @unknown default:
        break
      }
    }
    .accessibilityAction(
      named: Text(
        "Move Input Left",
        bundle: #bundle,
        comment: "Accessibility action that decreases a tone curve point's Input."
      )
    ) {
      onOffset(-ToneCurve.fineCoordinateStep, 0)
    }
    .accessibilityAction(
      named: Text(
        "Move Input Right",
        bundle: #bundle,
        comment: "Accessibility action that increases a tone curve point's Input."
      )
    ) {
      onOffset(ToneCurve.fineCoordinateStep, 0)
    }
    .accessibilityIdentifier(
      "tone-curve-point-\(pointID.accessibilityIdentifierComponent)"
    )
  }

  private var accessibilityHint: Text {
    if pointID.isEndpoint {
      Text(
        "Tap to activate without moving. Drag the chart to move Input and Output. Endpoints cannot be deleted.",
        bundle: #bundle,
        comment: "Explains selection and deletion protection for a curve endpoint."
      )
    } else {
      Text(
        "Tap to activate without moving. Touch and hold for Delete.",
        bundle: #bundle,
        comment: "Explains tap selection and context-menu deletion for a curve point."
      )
    }
  }
}

/// Draws one point dot as a conventional accessible button.
private struct ToneCurvePointHandleButton: View {

  let isSelected: Bool
  let tint: Color
  let onSelect: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: onSelect) {
      Circle()
        .fill(isSelected ? tint : Color(uiColor: .systemBackground))
        .frame(width: 16, height: 16)
        .overlay {
          Circle()
            .stroke(tint, lineWidth: 2)
        }
        .frame(width: 44, height: 44)
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
  }
}

/// Labels the horizontal curve regions without taking chart gestures.
private struct ToneCurveAxisLabels: View {

  var body: some View {
    HStack {
      Text(
        "Shadows",
        bundle: #bundle,
        comment: "Darkest horizontal region of a tone curve."
      )
      Spacer()
      Text(
        "Midtones",
        bundle: #bundle,
        comment: "Middle horizontal region of a tone curve."
      )
      Spacer()
      Text(
        "Highlights",
        bundle: #bundle,
        comment: "Brightest horizontal region of a tone curve."
      )
    }
    .font(.caption2)
    .foregroundStyle(.tertiary)
  }
}

/// Explains every direct graph gesture near the editing surface.
private struct ToneCurveGestureGuide: View {

  let channel: ToneCurveFeature.Channel
  let isGanged: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      ToneCurveGestureHint(
        title: isGanged
          ? Text(
            "Link on · edit YRGB together",
            bundle: #bundle,
            comment: "Explains that Tone Curve edits are linked."
          )
          : Text(
            "Link off · edit \(channel.shortName) only",
            bundle: #bundle,
            comment: "Explains that only the active Tone Curve channel changes."
          ),
        systemImage: "link"
      )
      ToneCurveGestureHint(
        title: Text(
          "Drag anywhere · move Input + Output",
          bundle: #bundle,
          comment: "Explains the reduced-gain relative trackpad gesture."
        ),
        systemImage: "hand.draw"
      )
      ToneCurveGestureHint(
        title: Text(
          "Hold the active curve · add a point",
          bundle: #bundle,
          comment: "Explains the active-curve point insertion gesture."
        ),
        systemImage: "plus.circle"
      )
      ToneCurveGestureHint(
        title: Text(
          "Hold a point · delete",
          bundle: #bundle,
          comment: "Explains the point context-menu deletion gesture."
        ),
        systemImage: "trash"
      )
    }
    .font(.caption2)
    .foregroundStyle(.secondary)
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// Displays one concise localized gesture instruction.
private struct ToneCurveGestureHint: View {

  let title: Text
  let systemImage: String

  var body: some View {
    Label {
      title
    } icon: {
      Image(systemName: systemImage)
        .frame(width: 14)
    }
  }
}

extension ToneCurveFeature.Channel {

  /// A stable lowercase token suitable for local accessibility identifiers.
  fileprivate var identifierComponent: String {
    switch self {
    case .y:
      "y"
    case .red:
      "red"
    case .green:
      "green"
    case .blue:
      "blue"
    }
  }

  /// A concise spoken name for the channel picker.
  fileprivate var accessibilityName: String {
    switch self {
    case .y:
      "Y"
    case .red:
      "Red"
    case .green:
      "Green"
    case .blue:
      "Blue"
    }
  }

  fileprivate var shortName: String {
    switch self {
    case .y:
      "Y"
    case .red:
      "R"
    case .green:
      "G"
    case .blue:
      "B"
    }
  }

  fileprivate var tint: Color {
    switch self {
    case .y:
      Color(uiColor: .label)
    case .red:
      Color(uiColor: .systemRed)
    case .green:
      Color(uiColor: .systemGreen)
    case .blue:
      Color(uiColor: .systemBlue)
    }
  }
}

extension ToneCurvePointID {

  fileprivate var accessibilityIdentifierComponent: String {
    switch self {
    case .blackEndpoint:
      "black"
    case .whiteEndpoint:
      "white"
    case .interior(let id):
      id.uuidString
    }
  }
}

#Preview("YRGB Tone Curve UI") {
  @Previewable @State var value = IdentifiedToneCurves()

  ScrollView {
    ToneCurveEditor(value: $value)
      .padding(16)
  }
}
