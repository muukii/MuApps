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
    case load
    case signIn(accountID: String?, consent: Bool)
    case select(String)
    case signOut(String)
    case explain
  }

  private struct Operation: Identifiable {
    let id = UUID()
    let action: Action
  }

  private static var connectedSession: ChatGPTAccountSession?

  @Environment(\.dismiss) private var dismiss
  @Environment(\.openURL) private var openURL

  private let request: Request
  @State private var operation: Operation? = .init(action: .load)
  @State private var accounts: [ChatGPTAccountSession.Account] = []
  @State private var accountID: String?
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
        .disabled(operation != nil)
      if let message {
        Text(message)
          .font(.callout)
          .foregroundStyle(.secondary)
      }
      HStack {
        Button("Open in ChatGPT") {
          if let url = ChatGPTURLBuilder.buildURL(text: request.text, context: request.context) {
            openURL(url)
          }
        }
        .disabled(operation != nil)
        Spacer()
        if let operation {
          ProgressView().controlSize(.small)
          switch operation.action {
          case .load, .signIn, .explain:
            Button("Cancel", action: cancel)
          case .select, .signOut:
            EmptyView()
          }
        }
        Button("Done") { dismiss() }
        Button(output.isEmpty ? "Explain" : "Explain Again") { start(.explain) }
          .buttonStyle(.borderedProminent)
          .disabled(modelID == nil || operation != nil)
      }
    }
    .padding(20)
    .frame(minWidth: 500, idealWidth: 560, minHeight: 360, idealHeight: 440)
    .task(id: operation?.id) { [operation] in
      if let operation { await run(operation) }
    }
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
      if !accounts.isEmpty {
        Picker("ChatGPT account", selection: Binding(
          get: { accountID },
          set: { if let id = $0, id != accountID { start(.select(id)) } }
        )) {
          ForEach(accounts) { account in
            Text(account.label).tag(Optional(account.id))
          }
        }
      }
      HStack {
        let account = accounts.first { $0.id == accountID }
        if let account, account.signedIn {
          Button("Sign Out") { start(.signOut(account.id)) }
          if !account.canInfer {
            Button("Enable ChatGPT Plan Usage") { start(.signIn(accountID: account.id, consent: true)) }
          } else if models.isEmpty {
            Button("Reload Models") { start(.load) }
          }
        } else {
          Button("Continue with ChatGPT") { start(.signIn(accountID: account?.id, consent: false)) }
        }
        if !accounts.isEmpty {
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

  private func cancel() {
    operation = nil
    message = "Canceled."
  }

  private func run(_ job: Operation) async {
    guard operation?.id == job.id, !Task.isCancelled else { return }
    defer {
      if operation?.id == job.id { operation = nil }
    }
    do {
      let session = try Self.accountSession()
      switch job.action {
      case .explain:
        guard let accountID, let modelID else { return }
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
        return
      case .load:
        break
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
        output = ""
      }
      await readAccounts(session, for: job.id)
      guard operation?.id == job.id else { return }
      let previousModelID = modelID
      models = []
      modelID = nil
      if let accountID, accounts.first(where: { $0.id == accountID })?.canInfer == true {
        let available = try await ChatGPTModelClient().models(account: session, accountID: accountID)
        guard operation?.id == job.id else { return }
        models = available
        modelID = available.first(where: { $0.id == previousModelID })?.id ?? available.first?.id
        if available.isEmpty { message = "No models are available for this account." }
      }
    } catch {
      guard operation?.id == job.id, !Task.isCancelled else { return }
      if let session = Self.connectedSession {
        await readAccounts(session, for: job.id)
      }
      guard operation?.id == job.id else { return }
      switch error {
      case let error as ChatGPTPlanError:
        message = error.localizedDescription
      case let error as HTTPFailure:
        message = error.localizedDescription
      default:
        message = "Verse couldn’t finish the ChatGPT request."
      }
    }
  }

  private static func accountSession() throws -> ChatGPTAccountSession {
    if let connectedSession { return connectedSession }
    let session = try ChatGPTAccountSession(
      appName: "Verse", keychainService: "app.muukii.verse.chatgpt-plan"
    )
    connectedSession = session
    return session
  }

  private func readAccounts(_ session: ChatGPTAccountSession, for id: UUID) async {
    let (accounts, activeID) = await session.accounts()
    guard operation?.id == id else { return }
    if activeID != accountID || accounts.first(where: { $0.id == activeID })?.canInfer != true {
      models = []
      modelID = nil
    }
    if activeID != accountID { output = "" }
    self.accounts = accounts
    accountID = activeID
  }

  private func append(_ delta: String, for id: UUID) {
    guard operation?.id == id else { return }
    output += delta
  }

}
#endif
