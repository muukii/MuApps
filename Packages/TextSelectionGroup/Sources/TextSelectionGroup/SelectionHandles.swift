import CoreGraphics

/// Touch areas of the two selection handles.
///
/// The areas grow away from the selected text. Touches on the text between the
/// handles are left to the content, so a row can still be swiped there even when
/// a short word is selected.
struct SelectionHandles {
  /// The selected part of the first line, which shows the start handle on its leading edge.
  let firstLine: CGRect
  /// The selected part of the last line, which shows the end handle on its trailing edge.
  let lastLine: CGRect

  func contains(_ point: CGPoint) -> Bool {
    let outward: CGFloat = 24
    // The start knob sits above its line and the end knob sits below.
    let knobReach = CGSize(width: 12, height: 24)
    let startInward = min(8, firstLine.width / 4)
    let endInward = min(8, lastLine.width / 4)

    return [
      CGRect(x: firstLine.minX - outward, y: firstLine.minY, width: outward + startInward, height: firstLine.height),
      CGRect(x: firstLine.minX - knobReach.width, y: firstLine.minY - knobReach.height, width: knobReach.width * 2, height: knobReach.height),
      CGRect(x: lastLine.maxX - endInward, y: lastLine.minY, width: outward + endInward, height: lastLine.height),
      CGRect(x: lastLine.maxX - knobReach.width, y: lastLine.maxY, width: knobReach.width * 2, height: knobReach.height),
    ].contains { $0.contains(point) }
  }
}
