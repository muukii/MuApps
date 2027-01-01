#if os(macOS)
import AppKit
#else
import SafariServices
#endif
import ChatGPTPlan
import SwiftUI

/// Present one request in a sheet. The host supplies its own preview and builds the input only on Send.
public struct ChatGPTRequestSheet<Preview: View>: View {
  private let chatGPT: ChatGPTPlanSession
  private let title: String
  private let instructions: String?
  private let input: @MainActor @Sendable () throws -> String
  private let disclosure: String
  private let sendTitle: String
  private let resendTitle: String
  private let openInChatGPT: (@MainActor @Sendable () -> URL?)?
  private let showsDiagnostics: Bool
  private let preview: Preview

  private enum Action {
    case signIn(accountID: String?, consent: Bool)
    case select(String)
    case signOut(String)
    case send(accountID: String, modelID: String)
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

  @State private var diagnostics: RequestDiagnostics?
  @State private var operation: Operation?
  @State private var accounts: ChatGPTAccountSession.AccountSnapshot?
  @State private var accountLoadAttempt = 0
  @State private var modelLoad: ModelLoad?
  @State private var models: [ChatGPTModelClient.Model] = []
  @State private var modelID: String?
  @State private var output = ""
  @State private var message: String?
  #if os(iOS)
    @State private var signInBrowser = SignInBrowser()
  #endif

  public init(
    session: ChatGPTPlanSession,
    title: String,
    instructions: String? = nil,
    input: @escaping @MainActor @Sendable () throws -> String,
    disclosure: String,
    sendTitle: String = "Send",
    resendTitle: String = "Send Again",
    openInChatGPT: (@MainActor @Sendable () -> URL?)? = nil,
    showsDiagnostics: Bool = false,
    @ViewBuilder preview: () -> Preview
  ) {
    self.chatGPT = session
    self.title = title
    self.instructions = instructions
    self.input = input
    self.disclosure = disclosure
    self.sendTitle = sendTitle
    self.resendTitle = resendTitle
    self.openInChatGPT = openInChatGPT
    self.showsDiagnostics = showsDiagnostics
    self.preview = preview()
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title)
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
      ViewThatFits(in: .horizontal) {
        HStack {
          externalChatButton
          Spacer()
          requestControls
        }
        VStack(alignment: .trailing) {
          requestControls
          externalChatButton
        }
      }
      .frame(maxWidth: .infinity, alignment: .trailing)
    }
    .padding(20)
    #if os(macOS)
      .frame(minWidth: 500, idealWidth: 560, minHeight: 360, idealHeight: 440)
    #else
      .background { SignInBrowser.PresentationAnchor(browser: signInBrowser).frame(width: 0, height: 0) }
    #endif
    .task(id: operation?.id) { [operation] in
      if let operation { await run(operation) }
    }
    .task(id: modelLoad?.id) { [modelLoad] in
      if let modelLoad { await loadModels(modelLoad) }
    }
    .task(id: accountLoadAttempt) { await observeAccounts() }
  }

  @ViewBuilder
  private var externalChatButton: some View {
    if let openInChatGPT {
      Button("Open in ChatGPT") {
        if let url = openInChatGPT() { openURL(url) }
      }
      .disabled(operation != nil || modelLoad != nil)
    }
  }

  @ViewBuilder
  private var requestControls: some View {
    if let operation {
      ProgressView().controlSize(.small)
      switch operation.action {
      case .signIn, .send:
        Button("Cancel") { cancelOperation() }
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
    Button(output.isEmpty ? sendTitle : resendTitle) {
      if let account = accounts?.selected, account.canInfer, let modelID {
        start(.send(accountID: account.id, modelID: modelID))
      }
    }
    .buttonStyle(.borderedProminent)
    .disabled(modelID == nil || operation != nil || modelLoad != nil)
  }

  private var scrollContent: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        preview
        if let diagnostics {
          RequestDetails(diagnostics: diagnostics)
        }
        if output.isEmpty {
          Text(disclosure + " The request uses your ChatGPT plan and its limits.")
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
      ViewThatFits(in: .horizontal) {
        HStack { accountActions }
        VStack(alignment: .leading) { accountActions }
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

  @ViewBuilder
  private var accountActions: some View {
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
    if accounts?.saved.isEmpty == false {
      Button("Add Account") { start(.signIn(accountID: nil, consent: false)) }
    }
  }

  private func start(_ action: Action) {
    message = nil
    operation = .init(action: action)
  }

  private func cancelOperation() {
    operation = nil
    message = "Canceled."
  }

  private func observeAccounts() async {
    do {
      let session = try chatGPT.accountSession()
      for await snapshot in await session.accountUpdates() {
        guard !Task.isCancelled else { return }
        let previous = accounts?.selected
        let current = snapshot.selected
        accounts = snapshot
        guard previous?.id != current?.id || previous?.canInfer != current?.canInfer else { continue }
        if case .send = operation?.action { operation = nil }
        output = ""
        diagnostics = nil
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
      let session = try chatGPT.accountSession()
      switch job.action {
      case .send(let accountID, let modelID):
        output = ""
        diagnostics = showsDiagnostics ? RequestDiagnostics(model: modelID) : nil
        try await ChatGPTInferenceClient().stream(
          account: session,
          accountID: accountID,
          model: modelID,
          input: try input(),
          instructions: instructions
        ) { @MainActor update in
          receive(update, for: job.id)
        }
      case .signIn(let accountID, let consent):
        #if os(iOS)
          defer { signInBrowser.close(id: job.id) }
        #endif
        try await session.signIn(accountID: accountID, requestPlanConsent: consent) { @MainActor url in
          #if os(macOS)
            !Task.isCancelled && NSWorkspace.shared.open(url)
          #else
            signInBrowser.open(url, id: job.id) {
              if operation?.id == job.id { cancelOperation() }
            }
          #endif
        }
      case .select(let id):
        try await session.select(id)
      case .signOut(let accountID):
        if try await !session.signOut(accountID: accountID), operation?.id == job.id {
          message = "Signed out in \(chatGPT.appName). ChatGPT could not confirm revocation."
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
      message = "\(chatGPT.appName) couldn’t finish the ChatGPT request."
    }
  }

  private func receive(_ update: ChatGPTInferenceClient.Update, for id: UUID) {
    guard operation?.id == id else { return }
    switch update {
    case .text(let delta):
      output += delta
    case .format(let format):
      diagnostics?.format = format
    case .completed(let usage):
      diagnostics?.usage = usage
    case .headers:
      break
    }
  }
}

private struct RequestDiagnostics {
  let model: String
  var format: ChatGPTInferenceClient.ResponseFormat?
  var usage: ChatGPTInferenceClient.Usage?
}

private struct RequestDetails: View {
  let diagnostics: RequestDiagnostics

  var body: some View {
    DisclosureGroup("Request details") {
      VStack(spacing: 6) {
        LabeledContent("Model", value: diagnostics.model)
        if let format = diagnostics.format {
          switch format {
          case .eventStream: LabeledContent("Response", value: "Event stream")
          case .json: LabeledContent("Response", value: "JSON")
          }
        }
        if let input = diagnostics.usage?.inputTokens {
          LabeledContent("Input tokens", value: input.formatted())
        }
        if let output = diagnostics.usage?.outputTokens {
          LabeledContent("Output tokens", value: output.formatted())
        }
        if let total = diagnostics.usage?.totalTokens {
          LabeledContent("Total tokens", value: total.formatted())
        }
      }
      .font(.callout.monospacedDigit())
    }
  }
}

#if os(iOS)
@MainActor
private final class SignInBrowser: NSObject, SFSafariViewControllerDelegate {

  struct PresentationAnchor: UIViewControllerRepresentable {
    let browser: SignInBrowser

    func makeUIViewController(context: Context) -> UIViewController {
      UIViewController()
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
      browser.presenter = controller
    }
  }

  private weak var presenter: UIViewController?
  private var presentation: (id: UUID, safari: SFSafariViewController, onDismiss: @MainActor @Sendable () -> Void)?

  func open(_ url: URL, id: UUID, onDismiss: @escaping @MainActor @Sendable () -> Void) -> Bool {
    guard !Task.isCancelled, presentation == nil,
      let presenter, presenter.viewIfLoaded?.window != nil, presenter.presentedViewController == nil
    else { return false }

    let safari = SFSafariViewController(url: url)
    safari.delegate = self
    // Keep the request sheet and its callback task presented while Safari is open.
    safari.modalPresentationStyle = .overFullScreen
    presentation = (id, safari, onDismiss)
    presenter.present(safari, animated: true)
    return true
  }

  func close(id: UUID) {
    guard let presentation, presentation.id == id else { return }
    self.presentation = nil
    presentation.safari.dismiss(animated: true)
  }

  func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
    guard let presentation, presentation.safari === controller else { return }
    self.presentation = nil
    presentation.onDismiss()
  }
}
#endif
