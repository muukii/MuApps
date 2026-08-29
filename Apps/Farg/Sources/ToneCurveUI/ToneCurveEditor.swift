//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import MuDesignSystem
import SwiftUI
import ToneCurveCore
import UIKit

/// A reusable YRGB tone curve authoring surface.
///
/// The editor owns only interaction state such as the selected channel and
/// point. Authored curve values flow through the supplied binding. It does not
/// apply those values to an image or prescribe any rendering semantics.
public struct ToneCurveEditor: View {

  @Binding private var value: ToneCurveEditorValue
  @State private var selectedChannel: ToneCurveChannel = .y
  @State private var selectedPointID: ToneCurve.Point.ID? = .blackEndpoint

  /// Creates an editor for a bound YRGB value.
  public init(value: Binding<ToneCurveEditorValue>) {
    _value = value
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      ToneCurveEditorHeader(
        channel: selectedChannel,
        isResetDisabled: value[selectedChannel].isNeutral,
        onReset: resetSelectedChannel
      )
      
      Grid {
        GridRow { 
          ZStack {
            switch selectedChannel {
            case .y:
              ToneCurveChannelEditor(
                channel: .y,
                value: value,
                curve: $value.y,
                selectedPointID: $selectedPointID
              )
            case .red:
              ToneCurveChannelEditor(
                channel: .red,
                value: value,
                curve: $value.red,
                selectedPointID: $selectedPointID
              )
            case .green:
              ToneCurveChannelEditor(
                channel: .green,
                value: value,
                curve: $value.green,
                selectedPointID: $selectedPointID
              )
            case .blue:
              ToneCurveChannelEditor(
                channel: .blue,
                value: value,
                curve: $value.blue,
                selectedPointID: $selectedPointID
              )
            }
          }
          
          ToneCurveChannelPicker(
            selection: $selectedChannel
          )
          .padding(.horizontal, 8)
          .fixedSize(horizontal: true, vertical: false)
        }
        GridRow { 
          ToneCurveAxisLabels()
          EmptyView()
        }
      }
          
      ToneCurveGestureGuide()
        .frame(maxWidth: 300)
    }
    .onChange(of: selectedChannel) {
      selectedPointID = .blackEndpoint
    }
  }

  private func resetSelectedChannel() {
    withAnimation(.snappy) {
      value.reset(channel: selectedChannel)
      selectedPointID = .blackEndpoint
    }
  }
}

/// Keeps channel identity and reset adjacent to the authored value.
private struct ToneCurveEditorHeader: View {

  let channel: ToneCurveChannel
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
            comment: "Restores the active tone curve channel."
          )
          Text(verbatim: channel.shortName)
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

  @Binding var selection: ToneCurveChannel

  var body: some View {
    VStack {
      ForEach(ToneCurveChannel.allCases) { channel in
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
      }
    }
    .sensoryFeedback(.impact, trigger: selection)
    .accessibilityIdentifier("tone-curve-channel-picker")
  }

}

/// Composes the direct-manipulation graph, guidance, and fallback point list.
private struct ToneCurveChannelEditor: View {

  let channel: ToneCurveChannel
  let value: ToneCurveEditorValue
  @Binding var curve: ToneCurve
  @Binding var selectedPointID: ToneCurve.Point.ID?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(spacing: 8) {
        ToneCurvePlot(
          value: value,
          activeChannel: channel,
          curve: $curve,
          selectedPointID: $selectedPointID,
          tint: channel.tint,
          onDeletePoint: deletePoint
        )  
      }
      .frame(maxWidth: .infinity)

    }
    .sensoryFeedback(
      .impact,
      trigger: curve.points
    )
    .onChange(of: curve.points) { _, points in
      guard let selectedPointID,
        points.contains(where: { $0.id == selectedPointID })
      else {
        self.selectedPointID = .blackEndpoint
        return
      }
    }
  }

  private func addPoint() {
    withAnimation(.snappy) {
      selectedPointID = curve.insertPointInLargestGap() ?? selectedPointID
    }
  }

  private func deletePoint(_ pointID: ToneCurve.Point.ID) {
    guard let index = curve.points.firstIndex(where: { $0.id == pointID }) else {
      return
    }
    let wasSelected = selectedPointID == pointID

    withAnimation(.snappy) {
      guard curve.removePoint(id: pointID) else { return }
      if wasSelected {
        let replacementIndex = min(index, curve.points.count - 1)
        selectedPointID = curve.points[replacementIndex].id
      }
    }
  }

}

/// Uses the entire chart as a relative trackpad for the selected point.
private struct ToneCurvePlot: View {

  private static let plotInset: CGFloat = 18

  let value: ToneCurveEditorValue
  let activeChannel: ToneCurveChannel
  @Binding var curve: ToneCurve
  @Binding var selectedPointID: ToneCurve.Point.ID?
  let tint: Color
  let onDeletePoint: @MainActor @Sendable (ToneCurve.Point.ID) -> Void

  @State private var relativeDrag: ToneCurveRelativeDrag?

  var body: some View {
    GeometryReader { geometry in
      let plotRect = Self.plotRect(in: geometry.size)

      ZStack {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
          .fill(Color.primary.opacity(0.035))

        ToneCurveCanvas(
          value: value,
          activeChannel: activeChannel,
          plotRect: plotRect
        )

        ToneCurveLineInsertionTarget(
          curve: curve,
          plotRect: plotRect,
          isEnabled: curve.canInsertPoint,
          onInsert: { location in
            insertPoint(at: location, plotRect: plotRect)
          }
        )

        ForEach(curve.points.enumerated(), id: \.element.id) { index, point in
          ToneCurvePointHandle(
            number: index + 1,
            point: point,
            isSelected: point.id == selectedPointID,
            tint: tint,
            onSelect: { selectedPointID = point.id },
            onOffset: { inputDelta, outputDelta in
              selectedPointID = point.id
              curve.offsetPoint(
                id: point.id,
                inputDelta: inputDelta,
                outputDelta: outputDelta
              )
            },
            onDelete: { onDeletePoint(point.id) }
          )
          .position(Self.position(for: point, in: plotRect))
        }
      }
      .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
      // A minimum distance preserves point taps. Once the drag wins, its high
      // priority intentionally keeps the enclosing controls ScrollView still.
      .highPriorityGesture(
        DragGesture(minimumDistance: 6)
          .onChanged { gesture in
            moveSelectedPoint(
              translation: gesture.translation,
              plotSize: plotRect.size
            )
          }
          .onEnded { _ in
            relativeDrag = nil
          }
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
        "Tap a numbered point to select it. Drag anywhere to move its Input and Output precisely, or touch and hold the active curve to add a point.",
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
    guard let activeDrag = relativeDrag else {
      guard let point = selectedPointID.flatMap(curve.point(id:)) else { return }
      relativeDrag = ToneCurveRelativeDrag(
        point: point,
        recognitionTranslation: translation
      )
      // The first callback establishes where tracking begins. Its touch-down-
      // based translation includes minimumDistance and must not edit the curve.
      return
    }

    let coordinate = activeDrag.coordinate(
      for: translation,
      plotSize: plotSize
    )
    curve.movePoint(
      id: activeDrag.pointID,
      input: coordinate.input,
      output: coordinate.output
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
        curve.insertPoint(
          input: insertion.input,
          output: insertion.output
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

  let value: ToneCurveEditorValue
  let activeChannel: ToneCurveChannel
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

      for channel in ToneCurveChannel.allCases where channel != activeChannel {
        context.stroke(
          ToneCurvePlotPath.path(
            curve: value[channel],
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
          curve: value[activeChannel],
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
private struct ToneCurvePlotPath {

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

/// Shows an ordered point number inside a 44-point selection target.
private struct ToneCurvePointHandle: View {

  let number: Int
  let point: ToneCurve.Point
  let isSelected: Bool
  let tint: Color
  let onSelect: @MainActor @Sendable () -> Void
  let onOffset: @MainActor @Sendable (Double, Double) -> Void
  let onDelete: @MainActor @Sendable () -> Void

  var body: some View {
    Group {
      if point.isEndpoint {
        ToneCurvePointHandleButton(
          number: number,
          isSelected: isSelected,
          tint: tint,
          onSelect: onSelect
        )
      } else {
        ToneCurvePointHandleButton(
          number: number,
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
            "tone-curve-delete-context-\(point.id.accessibilityIdentifierComponent)"
          )
        }
      }
    }
    .accessibilityLabel(
      Text(
        "Point \(number)",
        bundle: #bundle,
        comment: "Label for a numbered tone curve control point."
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
      "tone-curve-point-\(point.id.accessibilityIdentifierComponent)"
    )
  }

  private var accessibilityHint: Text {
    if point.isEndpoint {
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

/// Draws one numbered point as a conventional accessible button.
private struct ToneCurvePointHandleButton: View {

  let number: Int
  let isSelected: Bool
  let tint: Color
  let onSelect: @MainActor @Sendable () -> Void

  var body: some View {
    Button(action: onSelect) {
      Text(number, format: .number)
        .font(.caption2.weight(.bold))
        .monospacedDigit()
        .foregroundStyle(
          isSelected ? Color(uiColor: .systemBackground) : tint
        )
        .frame(width: 26, height: 26)
        .background(
          isSelected ? tint : Color(uiColor: .systemBackground),
          in: Circle()
        )
        .overlay {
          Circle()
            .stroke(tint, lineWidth: isSelected ? 2 : 1.5)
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

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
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

/// Lists every point by stable identity while displaying its current ordinal.
private struct ToneCurvePointList: View {

  let points: [ToneCurve.Point]
  let selectedPointID: ToneCurve.Point.ID?
  let tint: Color
  let canAddPoint: Bool
  let onAddPoint: @MainActor @Sendable () -> Void
  let onSelectPoint: @MainActor @Sendable (ToneCurve.Point.ID) -> Void
  let onDeletePoint: @MainActor @Sendable (ToneCurve.Point.ID) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 12) {
        Text(
          "Points",
          bundle: #bundle,
          comment: "Heading for the ordered tone curve point list."
        )
        .font(.caption.weight(.semibold))

        Text(points.count, format: .number)
          .font(.caption2)
          .foregroundStyle(.secondary)
          .padding(.horizontal, 7)
          .padding(.vertical, 3)
          .background(Color.primary.opacity(0.06), in: Capsule())

        Spacer(minLength: 12)

        Button(action: onAddPoint) {
          Label {
            Text(
              "Add Point",
              bundle: #bundle,
              comment: "Adds a tone curve point in the widest interval."
            )
          } icon: {
            Image(systemName: "plus")
          }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(canAddPoint == false)
        .accessibilityIdentifier("tone-curve-add-point")
      }

      VStack(spacing: 6) {
        ForEach(points.enumerated(), id: \.element.id) { index, point in
          ToneCurvePointRow(
            number: index + 1,
            point: point,
            isSelected: point.id == selectedPointID,
            tint: tint,
            onSelect: { onSelectPoint(point.id) },
            onDelete: { onDeletePoint(point.id) }
          )
        }
      }
    }
  }
}

/// Makes selection and deletion possible without targeting a dense chart.
private struct ToneCurvePointRow: View {

  let number: Int
  let point: ToneCurve.Point
  let isSelected: Bool
  let tint: Color
  let onSelect: @MainActor @Sendable () -> Void
  let onDelete: @MainActor @Sendable () -> Void

  var body: some View {
    HStack(spacing: 6) {
      Button(action: onSelect) {
        HStack(spacing: 10) {
          Text(number, format: .number)
            .font(.caption2.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(
              isSelected ? Color(uiColor: .systemBackground) : tint
            )
            .frame(width: 26, height: 26)
            .background(
              isSelected ? tint : Color(uiColor: .systemBackground),
              in: Circle()
            )
            .overlay {
              Circle().stroke(tint, lineWidth: 1.5)
            }

          ToneCurvePointRowDescription(point: point)

          Spacer(minLength: 8)

          ToneCurvePointCoordinates(
            input: point.input,
            output: point.output
          )
        }
        .padding(.leading, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityAddTraits(isSelected ? .isSelected : [])
      .accessibilityIdentifier(
        "tone-curve-point-row-\(point.id.accessibilityIdentifierComponent)"
      )

      if point.isEndpoint {
        Image(systemName: "trash.slash")
          .font(.caption)
          .foregroundStyle(.tertiary)
          .frame(width: 44, height: 44)
          .accessibilityLabel(
            Text(
              "Endpoint cannot be deleted",
              bundle: #bundle,
              comment: "Explains why a tone curve endpoint has no delete action."
            )
          )
      } else {
        Button(role: .destructive, action: onDelete) {
          Image(systemName: "trash")
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
          Text(
            "Delete Point \(number)",
            bundle: #bundle,
            comment: "Deletes one numbered interior tone curve point."
          )
        )
        .accessibilityIdentifier(
          "tone-curve-delete-\(point.id.accessibilityIdentifierComponent)"
        )
      }
    }
    .padding(.trailing, 4)
    .background(
      isSelected ? tint.opacity(0.12) : Color.primary.opacity(0.035),
      in: RoundedRectangle(cornerRadius: 12, style: .continuous)
    )
  }
}

/// Describes whether a point is an endpoint or an interior control point.
private struct ToneCurvePointRowDescription: View {

  let point: ToneCurve.Point

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      switch point.id {
      case .blackEndpoint:
        Text(
          "Black",
          bundle: #bundle,
          comment: "Name of the black endpoint in a tone curve point list."
        )
      case .whiteEndpoint:
        Text(
          "White",
          bundle: #bundle,
          comment: "Name of the white endpoint in a tone curve point list."
        )
      case .interior:
        Text(
          "Control Point",
          bundle: #bundle,
          comment: "Name of an interior tone curve point."
        )
      }

      if point.isEndpoint {
        Text(
          "Editable Endpoint",
          bundle: #bundle,
          comment: "Marks a movable but non-removable endpoint in a tone curve point list."
        )
        .font(.caption2)
        .foregroundStyle(.secondary)
      } else {
        Text(
          "Editable",
          bundle: #bundle,
          comment: "Marks an interior tone curve point that can be edited."
        )
        .font(.caption2)
        .foregroundStyle(.secondary)
      }
    }
    .font(.caption)
  }
}

/// Displays compact, locale-aware coordinates in a point row.
private struct ToneCurvePointCoordinates: View {

  let input: Double
  let output: Double

  var body: some View {
    VStack(alignment: .trailing, spacing: 1) {
      Text(
        "In \(input, format: .percent.precision(.fractionLength(0)))",
        bundle: #bundle,
        comment: "Compact input coordinate in a tone curve point row."
      )
      Text(
        "Out \(output, format: .percent.precision(.fractionLength(0)))",
        bundle: #bundle,
        comment: "Compact output coordinate in a tone curve point row."
      )
    }
    .font(.caption2)
    .monospacedDigit()
    .foregroundStyle(.secondary)
  }
}

extension ToneCurveChannel {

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

extension ToneCurve.Point.ID {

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
  @Previewable @State var value = ToneCurveEditorValue()

  ScrollView {
    ToneCurveEditor(value: $value)
      .padding(16)
  }
}
