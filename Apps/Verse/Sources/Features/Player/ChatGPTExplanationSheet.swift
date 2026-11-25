#if os(macOS) && DEBUG
import AppKit
import ChatGPTPlan
import SwiftUI

struct ChatGPTExplanationSheet: View {

  struct Request: Identifiable {
    let id = UUID()
    let text: String
    let context: String
  }

  private enum Action {
    case signIn(accountID: String?, consent: Bool)
    case select(String)
    case signOut(String)
    case explain(accountID: String, modelID: String)
  }

  private struct Operation: Identifiable {
    let id = UUID()
    let action: Action
  }

  private struct ModelLoad: Identifiable {
    let id = UUID()
    let accountID: String
  }

  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL
  @Environment(\.verseChatGPT) private var chatGPT

  private let request: Request
  @State private var operation: Operation?
  @State private var accounts: ChatGPTAccountSession.AccountSnapshot?
  @State private var accountLoadAttempt = 0
  @State private var modelLoad: ModelLoad?
  @State private var models: [ChatGPTModelClient.Model] = []
  @State private var modelID: String?
  @State private var output = ""
  @State private var message: String?

  init(request: Request) {
    self.request = request
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Explain with ChatGPT")
        .font(.headline)
      scrollContent
      Divider()
      accountControls
        .disabled(operation != nil || modelLoad != nil || accounts == nil)
      if let message {
        HStack {
          Text(message)
            .font(.callout)
            .foregroundStyle(.secondary)
          if accounts == nil {
            Button("Retry") {
              self.message = nil
              accountLoadAttempt += 1
            }
          }
        }
      }
      HStack {
        Button("Open in ChatGPT") {
          if let url = ChatGPTURLBuilder.buildURL(text: request.text, context: request.context) {
            openURL(url)
          }
        }
        .disabled(operation != nil || modelLoad != nil)
        Spacer()
        if let operation {
          ProgressView().controlSize(.small)
          switch operation.action {
          case .signIn, .explain:
            Button("Cancel") {
              self.operation = nil
              message = "Canceled."
            }
          case .select, .signOut:
            EmptyView()
          }
        } else if modelLoad != nil {
          ProgressView().controlSize(.small)
          Button("Cancel") {
            modelLoad = nil
            message = "Canceled."
          }
        }
        Button("Done") { dismiss() }
        Button(output.isEmpty ? "Explain" : "Explain Again") {
          if let account = accounts?.selected, account.canInfer, let modelID {
            start(.explain(accountID: account.id, modelID: modelID))
          }
        }
        .buttonStyle(.borderedProminent)
        .disabled(modelID == nil || operation != nil || modelLoad != nil)
      }
    }
    .padding(20)
    .frame(minWidth: 500, idealWidth: 560, minHeight: 360, idealHeight: 440)
    .task(id: operation?.id) { [operation] in
      if let operation { await run(operation) }
    }
    .task(id: modelLoad?.id) { [modelLoad] in
      if let modelLoad { await loadModels(modelLoad) }
    }
    .task(id: accountLoadAttempt) { await observeAccounts() }
  }

  private var scrollContent: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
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
        if output.isEmpty {
          Text("Verse sends the selected subtitle and its context to OpenAI for this explanation. The request uses your ChatGPT plan and its limits.")
            .foregroundStyle(.secondary)
          Link("OpenAI Privacy Policy", destination: URL(string: "https://openai.com/policies/privacy-policy/")!)
        } else {
          Divider()
          Text(verbatim: output)
            .textSelection(.enabled)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private var accountControls: some View {
    VStack(alignment: .leading, spacing: 8) {
      let saved = accounts?.saved ?? []
      if !saved.isEmpty {
        Picker("ChatGPT account", selection: Binding(
          get: { accounts?.selectedID },
          set: { if let id = $0, id != accounts?.selectedID { start(.select(id)) } }
        )) {
          ForEach(saved) { account in
            Text(account.label).tag(Optional(account.id))
          }
        }
      }
      HStack {
        let account = accounts?.selected
        if let account, account.signedIn || account.requiresSignIn {
          Button("Sign Out") { start(.signOut(account.id)) }
          if account.requiresSignIn {
            Button("Sign In Again") { start(.signIn(accountID: account.id, consent: false)) }
          } else if !account.canInfer {
            Button("Enable ChatGPT Plan Usage") { start(.signIn(accountID: account.id, consent: true)) }
          } else if models.isEmpty {
            Button("Reload Models") {
              message = nil
              modelLoad = .init(accountID: account.id)
            }
          }
        } else {
          Button("Continue with ChatGPT") { start(.signIn(accountID: account?.id, consent: false)) }
        }
        if !saved.isEmpty {
          Button("Add Account") { start(.signIn(accountID: nil, consent: false)) }
        }
      }
      if !models.isEmpty {
        Picker("Model", selection: $modelID) {
          ForEach(models) { model in
            Text(model.displayName).tag(Optional(model.id))
          }
        }
      }
    }
  }

  private func start(_ action: Action) {
    message = nil
    operation = .init(action: action)
  }

  private func observeAccounts() async {
    do {
      guard let chatGPT else { return }
      let session = try chatGPT.accountSession()
      for await snapshot in await session.accountUpdates() {
        guard !Task.isCancelled else { return }
        let previous = accounts?.selected
        let current = snapshot.selected
        accounts = snapshot
        guard previous?.id != current?.id || previous?.canInfer != current?.canInfer else { continue }
        if case .explain = operation?.action { operation = nil }
        output = ""
        models = []
        modelID = nil
        modelLoad = nil
        if let current, current.canInfer { modelLoad = .init(accountID: current.id) }
      }
    } catch {
      message = error.localizedDescription
    }
  }

  private func loadModels(_ load: ModelLoad) async {
    defer {
      if modelLoad?.id == load.id { modelLoad = nil }
    }
    do {
      guard let chatGPT else { return }
      let session = try chatGPT.accountSession()
      let available = try await ChatGPTModelClient().models(account: session, accountID: load.accountID)
      guard modelLoad?.id == load.id, !Task.isCancelled else { return }
      models = available
      modelID = available.first?.id
      if available.isEmpty { message = "No models are available for this account." }
    } catch {
      guard modelLoad?.id == load.id, !Task.isCancelled else { return }
      showError(error)
    }
  }

  private func run(_ job: Operation) async {
    guard operation?.id == job.id, !Task.isCancelled else { return }
    defer {
      if operation?.id == job.id { operation = nil }
    }
    do {
      guard let chatGPT else { return }
      let session = try chatGPT.accountSession()
      switch job.action {
      case .explain(let accountID, let modelID):
        output = ""
        let input = try ExplanationPrompt.buildUserPrompt(text: request.text, context: request.context)
        try await ChatGPTInferenceClient().stream(
          account: session,
          accountID: accountID,
          model: modelID,
          input: input,
          instructions: ExplanationPrompt.buildSystemInstruction()
        ) { update in
          if case .text(let delta) = update {
            await append(delta, for: job.id)
          }
        }
      case .signIn(let accountID, let consent):
        try await session.signIn(accountID: accountID, requestPlanConsent: consent) { url in
          await MainActor.run { NSWorkspace.shared.open(url) }
        }
      case .select(let id):
        try await session.select(id)
      case .signOut(let accountID):
        if try await !session.signOut(accountID: accountID), operation?.id == job.id {
          message = "Signed out in Verse. ChatGPT could not confirm revocation."
        }
      }
    } catch {
      guard operation?.id == job.id, !Task.isCancelled else { return }
      showError(error)
    }
  }

  private func showError(_ error: any Error) {
    switch error {
    case let error as ChatGPTPlanError:
      message = error.localizedDescription
    case let error as HTTPFailure:
      message = error.localizedDescription
    default:
      message = "Verse couldn’t finish the ChatGPT request."
    }
  }

  private func append(_ delta: String, for id: UUID) {
    guard operation?.id == id else { return }
    output += delta
  }

}
#endif
