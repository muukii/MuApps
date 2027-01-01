import ChatGPTPlanUI
import SwiftUI

struct ContentView: View {
  private struct Request: Identifiable {
    let id = UUID()
    let prompt: String
    let instructions: String?
  }

  private static let example = "Explain the phrase “a change of heart” and give two examples."
  let session: ChatGPTPlanSession

  @State private var prompt = Self.example
  @State private var instructions = ""
  @State private var request: Request?
  @FocusState private var isEditing: Bool

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Ask a question", text: $prompt, axis: .vertical)
            .lineLimit(5...12)
            .focused($isEditing)
            .accessibilityLabel("Prompt")
        } header: {
          HStack {
            Text("Prompt")
            Spacer()
            Menu("Examples", systemImage: "text.badge.plus") {
              Button("Explain an expression") {
                prompt = Self.example
              }
              Button("Translate into Japanese") {
                prompt = "Translate “I’m still getting the hang of it” into natural Japanese."
              }
              Button("Try a longer answer") {
                prompt = "Describe how a roll of film becomes a photograph, step by step."
              }
            }
            .foregroundStyle(.tint)
          }
        }

        Section("Instructions") {
          TextField("Optional, e.g. Keep it concise", text: $instructions, axis: .vertical)
            .lineLimit(2...6)
            .focused($isEditing)
            .accessibilityLabel("Instructions")
        }

        Section {
          Button {
            isEditing = false
            request = Request(
              prompt: prompt,
              instructions: instructions.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : instructions
            )
          } label: {
            Label("Review Request", systemImage: "arrow.right.circle.fill")
              .font(.headline)
              .frame(maxWidth: .infinity)
              .padding(.vertical, 6)
          }
          .buttonStyle(.borderedProminent)
          #if os(macOS)
            .keyboardShortcut(.return, modifiers: .command)
          #endif
          .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          .listRowInsets(EdgeInsets())
          .listRowBackground(Color.clear)
        } footer: {
          Text("Choose an account and model on the next screen. Only Send submits your request to OpenAI.")
        }
      }
      .navigationTitle("ChatGPT Plan")
      #if os(macOS)
      .formStyle(.grouped)
      .labelsHidden()
      #else
      .scrollDismissesKeyboard(.interactively)
      .toolbar {
        ToolbarItem(placement: .keyboard) {
          Button("Done") { isEditing = false }
        }
      }
      #endif
      .sheet(item: $request) { request in
        ChatGPTRequestSheet(
          session: session,
          title: "Review Request",
          instructions: request.instructions,
          input: { request.prompt },
          disclosure: "This demo sends your prompt and instructions to OpenAI.",
          showsDiagnostics: true
        ) {
          Text(verbatim: request.prompt)
            .font(.title3)
            .textSelection(.enabled)
          if let instructions = request.instructions {
            DisclosureGroup("Instructions") {
              Text(verbatim: instructions)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
          }
        }
      }
    }
  }
}
