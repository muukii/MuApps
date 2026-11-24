//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

import BrightroomUI

/// The zoom commands of the canvas the editor shows, as closures, so tests can
/// pass their own. The canvas area fills them from its
/// `ImageEditorCanvasReader`'s proxy.
@MainActor
struct CanvasCommands {

  var zoomIn: () -> Void
  var zoomOut: () -> Void
  var zoomToFit: () -> Void
  /// Zooms at once to a fraction of the way from the fit to the largest zoom
  /// (`ImageEditorCanvas.Zoom.fraction`).
  var zoomToFraction: (Double) -> Void

  /// Commands that do nothing: the model's until the canvas area appears.
  static let inactive = CanvasCommands(
    zoomIn: {},
    zoomOut: {},
    zoomToFit: {},
    zoomToFraction: { _ in }
  )
}

extension CanvasCommands {

  /// The commands of the canvas inside the reader that gave `canvas`. Each
  /// does nothing while no canvas is shown, such as while the image loads.
  init(_ canvas: ImageEditorCanvasProxy) {
    self.init(
      zoomIn: { canvas.zoomIn() },
      zoomOut: { canvas.zoomOut() },
      zoomToFit: { canvas.zoomToFit() },
      zoomToFraction: { canvas.zoom(toFraction: $0) }
    )
  }
}

/// The zoom commands of the toolbar, the keyboard and the menu bar. Each goes
/// to the canvas through `canvasCommands`.
extension PhotoEditorModel {

  /// Zooms in by a factor of two about the centre.
  func zoomIn() {
    canvasCommands.zoomIn()
  }

  /// Zooms out by a factor of two about the centre.
  func zoomOut() {
    canvasCommands.zoomOut()
  }

  func zoomToFit() {
    canvasCommands.zoomToFit()
  }

  /// Zooms at once to `fraction` of the way from the fit to the largest zoom
  /// (`ImageEditorCanvas.Zoom.fraction`).
  func setZoomFraction(_ fraction: Double) {
    canvasCommands.zoomToFraction(fraction)
  }
}
