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
        title: "Ask ChatGPT",
        instructions: ExplanationPrompt.buildSystemInstruction(),
        input: {
          try ExplanationPrompt.buildUserPrompt(
            text: request.text, context: request.context, targetLanguage: explanationLanguage.promptName
          )
        },
        disclosure: "When you choose Explain, Verse sends the subtitle and its context to OpenAI.",
        sendTitle: "Explain",
        sendSystemImage: "sparkle.magnifyingglass",
        resendTitle: "Explain Again",
        openInChatGPT: {
          ChatGPTURLBuilder.buildURL(text: request.text, context: request.context, language: explanationLanguage)
        }
      ) {
        subtitle
      } response: { output, streaming in
        ExplanationAnswer(output: output, target: request.text, streaming: streaming)
      }
    }
  }

  @Environment(\.colorScheme) private var colorScheme

  private var subtitle: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label("Subtitle", systemImage: "quote.opening")
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.secondary)
      Text(verbatim: request.text)
        .font(.title3.weight(.semibold))
        .textSelection(.enabled)
      if request.context != request.text {
        Divider()
        DisclosureGroup("Subtitle context") {
          Text(verbatim: request.context)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
            .textSelection(.enabled)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(Color(white: colorScheme == .dark ? 0.137 : 1), in: RoundedRectangle(cornerRadius: 14))
  }
}

private struct ExplanationAnswer: View {
  let output: String
  let target: String
  let streaming: Bool

  var body: some View {
    let sections = ExplanationSection.parse(output, target: target, streaming: streaming)
    VStack(alignment: .leading, spacing: 24) {
      ForEach(sections.indices, id: \.self) { index in
        let section = sections[index]
        VStack(alignment: .leading, spacing: 8) {
          if let title = section.title {
            Text(verbatim: title)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(.secondary)
              .accessibilityAddTraits(.isHeader)
          }
          Text(verbatim: section.text)
            .font(section.title == "Translation" ? .title3 : .body)
            .lineSpacing(4)
            .textSelection(.enabled)
        }
      }
    }
    .padding(.horizontal, 4)
  }
}

struct ExplanationSection: Equatable {
  let title: String?
  let text: String

  // Only interpret the headings promised by ExplanationPrompt v1. Keep unexpected responses readable.
  static func parse(_ output: String, target: String, streaming: Bool = false) -> [Self] {
    var sections: [Self] = []
    var title: String?
    var lines: [Substring] = []

    func finishSection() {
      let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
      if !text.isEmpty, title != "Input" || text != target {
        sections.append(Self(title: title, text: text))
      }
      lines.removeAll(keepingCapacity: true)
    }

    let headings = ["## Input", "## Translation", "## Explanation"]
    let chunks = output.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    for (index, line) in chunks.enumerated() {
      if headings.contains(String(line)) {
        finishSection()
        title = String(line.dropFirst(3))
      } else if streaming, index == chunks.count - 1, !line.isEmpty, headings.contains(where: { $0.hasPrefix(line) }) {
        // Wait for the rest of a heading before displaying it.
        break
      } else {
        lines.append(line)
      }
    }
    if streaming, title == "Input", target.hasPrefix(lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)) {
      return sections
    }
    finishSection()
    return sections
  }
}
