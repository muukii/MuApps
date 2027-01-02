import CoreGraphics

/// Touch areas of the two selection handles.
///
/// The areas grow away from the selected text. Touches on the text between the
/// handles are left to the content, so a row can still be swiped there even when
/// a short word is selected.
struct SelectionHandles {
  let start: CGRect
  let end: CGRect

  func contains(_ point: CGPoint) -> Bool {
    let outward: CGFloat = 24
    // The start knob sits above its line and the end knob sits below.
    let knobReach = CGSize(width: 12, height: 24)
    let isOnOneLine = start.minY == end.minY
    let inward = isOnOneLine ? min(8, (end.minX - start.minX) / 4) : 8

    return [
      CGRect(x: start.minX - outward, y: start.minY, width: outward + inward, height: start.height),
      CGRect(x: start.minX - knobReach.width, y: start.minY - knobReach.height, width: knobReach.width * 2, height: knobReach.height),
      CGRect(x: end.minX - inward, y: end.minY, width: outward + inward, height: end.height),
      CGRect(x: end.minX - knobReach.width, y: end.maxY, width: knobReach.width * 2, height: knobReach.height),
    ].contains { $0.contains(point) }
  }
}
