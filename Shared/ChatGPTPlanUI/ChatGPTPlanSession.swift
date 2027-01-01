import ChatGPTPlan

/// Keep one instance per app and share it across windows. Use a stable, app-specific Keychain service.
@MainActor
public final class ChatGPTPlanSession {
  let appName: String
  private let keychainService: String
  private var session: ChatGPTAccountSession?

  public init(appName: String, keychainService: String) {
    self.appName = appName
    self.keychainService = keychainService
  }

  // Delay Keychain access until the first sheet opens. A failed attempt can be retried.
  func accountSession() throws -> ChatGPTAccountSession {
    if let session { return session }
    let session = try ChatGPTAccountSession(appName: appName, keychainService: keychainService)
    self.session = session
    return session
  }
}
