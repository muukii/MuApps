#if os(macOS) && DEBUG
import SwiftUI

struct VerseChatGPTSettings: View {

  static let enabledKey = "inAppChatGPTEnabled"

  @AppStorage(VerseChatGPTSettings.enabledKey) private var isEnabled = false

  var body: some View {
    Toggle("Explain Subtitles in Verse", isOn: $isEnabled)
  }

}
#endif
