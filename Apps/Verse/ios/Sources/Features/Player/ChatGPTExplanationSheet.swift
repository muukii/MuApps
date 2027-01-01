import ChatGPTPlanUI
import SwiftUI

struct ChatGPTExplanationSheet: View {
  struct Request: Identifiable {
    let id = UUID()
    let text: String
    let context: String
  }

  @AppStorage(ExplanationLanguage.storageKey) private var explanationLanguage: ExplanationLanguage = .system
  @Environment(\.verseChatGPT) private var chatGPT
  let request: Request

  var body: some View {
    if let chatGPT {
      ChatGPTRequestSheet(
        session: chatGPT,
        title: "Explain with ChatGPT",
        instructions: ExplanationPrompt.buildSystemInstruction(),
        input: {
          try ExplanationPrompt.buildUserPrompt(
            text: request.text, context: request.context, targetLanguage: explanationLanguage.promptName
          )
        },
        disclosure: "Verse sends the selected subtitle and its context to OpenAI for this explanation.",
        sendTitle: "Explain",
        resendTitle: "Explain Again",
        openInChatGPT: {
          ChatGPTURLBuilder.buildURL(text: request.text, context: request.context, language: explanationLanguage)
        }
      ) {
        Text(request.text)
          .font(.title3)
          .textSelection(.enabled)
        if request.context != request.text {
          DisclosureGroup("Subtitle context") {
            Text(request.context)
              .frame(maxWidth: .infinity, alignment: .leading)
              .textSelection(.enabled)
          }
        }
      }
    }
  }
}
