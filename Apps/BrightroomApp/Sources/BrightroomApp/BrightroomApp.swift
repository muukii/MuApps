import PhotoEditor
import SwiftUI

/// Brightroom, a photo editor with one image per window.
@main
struct BrightroomApp: App {

  var body: some Scene {
    // The id names the windows AppKit restores at launch. Without one, SwiftUI
    // names them after the root view's type, and a window saved under another
    // type restores as no window at all.
    WindowGroup(id: "editor") {
      EditorWindow()
    }
    .defaultSize(width: 1200, height: 800)
    .commands {
      InspectorCommands()
      PhotoEditorCommands()
      OpenImageCommands()
    }
  }
}
