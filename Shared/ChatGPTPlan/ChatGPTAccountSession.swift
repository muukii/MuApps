import Foundation

public actor ChatGPTAccountSession {

  public struct Account: Identifiable, Sendable {
    public let id: String
    public let label: String
    public let signedIn: Bool
    public let canInfer: Bool
  }

  private let store: ChatGPTCredentialStore
  private let session: URLSession
  private let lease: CredentialLease?
  private let appName: String
  private var state: CredentialState
  private var refreshTask: Task<Tokens, any Error>?
  private var revision = 0
  private var signingIn = false
  private var signingOut = false

  /// Use a distinct, stable Keychain service for each consuming app.
  public init(appName: String, keychainService: String) throws {
    self.appName = appName
    self.lease = try CredentialLease(service: keychainService)
    let store = ChatGPTCredentialStore(service: keychainService)
    self.store = store
    self.state = try store.load()
    self.session = HTTPClient.session
  }

  init(store: ChatGPTCredentialStore, session: URLSession) throws {
    self.appName = "Fixture"
    self.lease = nil
    self.store = store
    self.state = try store.load()
    self.session = session
  }

  public func accounts() -> (saved: [Account], selectedID: String?) {
    let saved = state.registrations.map {
      Account(
        id: $0.clientID,
        label: "\($0.email ?? "ChatGPT account") · \($0.clientID.suffix(8))",
        signedIn: $0.tokens != nil,
        canInfer: $0.tokens?.canInfer == true
      )
    }
    return (saved, state.activeID)
  }

  public func select(_ clientID: String) throws {
    guard !signingIn, !signingOut, refreshTask == nil,
      state.registrations.contains(where: { $0.clientID == clientID })
    else {
      throw ChatGPTPlanError("Account cannot be switched during authentication or refresh.")
    }
    var updated = state
    updated.activeID = clientID
    try save(updated)
    revision += 1
  }

  public func signIn(
    accountID: String?,
    requestPlanConsent: Bool = false,
    openBrowser: @Sendable (URL) async -> Bool
  ) async throws {
    try Task.checkCancellation()
    guard !signingIn, !signingOut, refreshTask == nil else {
      throw ChatGPTPlanError("Authentication is already in progress.")
    }
    signingIn = true
    defer { signingIn = false }
    let existing = accountID == nil ? nil : selectedRegistration
    guard existing?.clientID == accountID else {
      throw ChatGPTPlanError("The selected ChatGPT account changed. Try again.")
    }
    let requestClientID = existing?.clientID ?? state.pendingClientID
    let oauthState = try OAuthUtilities.random()
    let nonce = try OAuthUtilities.random()
    let verifier = try OAuthUtilities.random()
    let listener = try OAuthCallbackListener(state: oauthState)
    let callback = try await listener.start()
    do {
      var components = URLComponents(string: "https://auth.openai.com/api/accounts/authorize")!
      var fields = [
        "client_id": requestClientID ?? "dynamic_agent_client",
        "ext_agent_host_id": state.hostID,
        "response_type": "code", "redirect_uri": callback.absoluteString,
        "scope": OAuthUtilities.scopes, "resource": OAuthUtilities.resource,
        "state": oauthState, "nonce": nonce, "code_challenge_method": "S256",
        "code_challenge": OAuthUtilities.challenge(verifier),
      ]
      if let existing {
        fields["id_token_hint"] = existing.tokens?.idToken
        fields["login_hint"] = existing.email
      } else if requestClientID == nil {
        fields["agent_name_hint"] = appName
      }
      if requestPlanConsent { fields["prompt"] = "consent" }
      components.percentEncodedQuery = String(decoding: OAuthUtilities.form(fields), as: UTF8.self)
      guard await openBrowser(components.url!) else {
        throw ChatGPTPlanError("Could not open the system browser.")
      }
      let returnedURL = try await withThrowingTaskGroup(of: URL.self) { group in
        group.addTask { try await listener.callback() }
        group.addTask {
          try await Task.sleep(for: .seconds(300))
          throw ChatGPTPlanError("Sign-in timed out. Start a new attempt.")
        }
        defer { group.cancelAll() }
        return try await group.next()!
      }
      let returned = try OAuthUtilities.callback(returnedURL, state: oauthState, clientID: requestClientID)
      if existing == nil {
        var updated = state
        updated.pendingClientID = returned.clientID
        try save(updated)
      }
      let request = HTTPClient.postForm(Self.tokenURL, fields: [
        "grant_type": "authorization_code", "client_id": returned.clientID,
        "code": returned.code, "code_verifier": verifier,
        "redirect_uri": callback.absoluteString, "resource": OAuthUtilities.resource,
      ])
      let response = try JSONDecoder().decode(TokenResponse.self, from: await HTTPClient.data(request, session: session))
      let receivedAt = Date()
      guard let idToken = response.id_token else {
        throw ChatGPTPlanError("Sign-in did not return an ID token.")
      }
      let jwks = try await HTTPClient.data(URLRequest(url: Self.jwksURL), session: session)
      let claims = try IDTokenValidator.validate(idToken, clientID: returned.clientID, nonce: nonce, jwks: jwks)
      if let existing, existing.subject != claims.sub {
        throw ChatGPTPlanError("The authenticated account differs from the selected registration.")
      }
      try Task.checkCancellation()
      let registration = Registration(
        clientID: returned.clientID, subject: claims.sub, email: claims.email,
        tokens: try response.tokens(now: receivedAt, nonce: nonce)
      )
      var updated = state
      if let index = updated.registrations.firstIndex(where: { $0.clientID == returned.clientID }) {
        guard updated.registrations[index].subject == claims.sub else {
          throw ChatGPTPlanError("Registration identity changed.")
        }
        updated.registrations[index] = registration
      } else {
        updated.registrations.append(registration)
      }
      updated.activeID = registration.clientID
      updated.pendingClientID = nil
      try save(updated)
      revision += 1
    } catch {
      await listener.cancel()
      throw error
    }
  }

  func accessToken(for accountID: String? = nil) async throws -> String {
    try Task.checkCancellation()
    guard !signingIn, !signingOut else { throw ChatGPTPlanError("Authentication is in progress.") }
    guard let selected = selectedRegistration,
      accountID == nil || accountID == selected.clientID,
      let tokens = selected.tokens
    else {
      throw ChatGPTPlanError("Sign in with ChatGPT first.")
    }
    guard tokens.canInfer else {
      throw ChatGPTPlanError("ChatGPT plan usage permission is missing. Sign in again and grant plan usage.")
    }
    if tokens.expiresAt.timeIntervalSinceNow > 60 {
      return tokens.accessToken
    }
    let expectedRevision = revision
    let renewed = try await refresh()
    try Task.checkCancellation()
    guard revision == expectedRevision else { throw CancellationError() }
    guard renewed.canInfer else {
      throw ChatGPTPlanError("Refreshed credentials no longer grant ChatGPT plan usage.")
    }
    return renewed.accessToken
  }

  private func refresh() async throws -> Tokens {
    if let refreshTask { return try await refreshTask.value }
    guard let registration = selectedRegistration, let oldTokens = registration.tokens,
      let refreshToken = oldTokens.refreshToken
    else {
      throw ChatGPTPlanError("No renewable session. Sign in again.")
    }
    let task = Task {
      defer { refreshTask = nil }
      do {
        let request = HTTPClient.postForm(Self.tokenURL, fields: [
          "grant_type": "refresh_token", "client_id": registration.clientID,
          "refresh_token": refreshToken, "resource": OAuthUtilities.resource,
        ])
        let response = try JSONDecoder().decode(TokenResponse.self, from: await HTTPClient.data(request, session: session))
        let receivedAt = Date()
        if let idToken = response.id_token {
          let jwks = try await HTTPClient.data(URLRequest(url: Self.jwksURL), session: session)
          let claims = try IDTokenValidator.validate(idToken, clientID: registration.clientID, nonce: nil, jwks: jwks)
          guard claims.sub == registration.subject else {
            throw ChatGPTPlanError("Refreshed identity changed.")
          }
          if let nonce = claims.nonce, nonce != oldTokens.nonce {
            throw ChatGPTPlanError("Refreshed ID-token nonce changed.")
          }
        }
        guard response.refresh_token != nil else {
          throw ChatGPTPlanError("Refresh response omitted the rotating refresh token.")
        }
        let tokens = try response.tokens(previous: oldTokens, now: receivedAt)
        try replaceSelectedTokens(tokens)
        return tokens
      } catch {
        if let failure = error as? HTTPFailure, Self.terminalRefreshCodes.contains(failure.code) {
          try replaceSelectedTokens(nil)
        }
        throw error
      }
    }
    refreshTask = task
    return try await task.value
  }

  /// Clears local credentials before attempting remote revocation.
  /// Returns whether revocation was confirmed or no refresh token was stored.
  public func signOut(accountID: String) async throws -> Bool {
    guard !signingIn, !signingOut, refreshTask == nil, let registration = selectedRegistration else {
      throw ChatGPTPlanError("Finish or cancel authentication and token refresh first.")
    }
    guard registration.clientID == accountID else {
      throw ChatGPTPlanError("The selected ChatGPT account changed. Try again.")
    }
    signingOut = true
    defer { signingOut = false }
    try replaceSelectedTokens(nil)
    revision += 1
    guard let refreshToken = registration.tokens?.refreshToken else { return true }
    // Once local credentials are removed, finish revocation even if the caller dismisses its UI.
    return await Task {
      await revoke(refreshToken, clientID: registration.clientID)
    }.value
  }

  private func revoke(_ refreshToken: String, clientID: String) async -> Bool {
    for attempt in 0..<3 {
      do {
        let discoveryURL = URL(string: "https://auth.openai.com/.well-known/openid-configuration")!
        let configuration = try await HTTPClient.data(URLRequest(url: discoveryURL), session: session)
        struct Discovery: Decodable { let revocation_endpoint: URL }
        let endpoint = try JSONDecoder().decode(Discovery.self, from: configuration).revocation_endpoint
        guard endpoint.scheme == "https", endpoint.host == "auth.openai.com",
          endpoint.user == nil, endpoint.password == nil, endpoint.port == nil
        else { return false }
        _ = try await HTTPClient.data(HTTPClient.postForm(endpoint, fields: [
          "token": refreshToken, "token_type_hint": "refresh_token", "client_id": clientID,
        ]), session: session)
        return true
      } catch {
        if let failure = error as? HTTPFailure, failure.status < 500 { break }
        if attempt < 2 { try? await Task.sleep(for: .seconds(1 << attempt)) }
      }
    }
    return false
  }

  private func replaceSelectedTokens(_ tokens: Tokens?) throws {
    guard let index = state.registrations.firstIndex(where: { $0.clientID == state.activeID })
    else { throw ChatGPTPlanError("No account is selected.") }
    var updated = state
    updated.registrations[index].tokens = tokens
    try save(updated)
  }

  private func save(_ updated: CredentialState) throws {
    try store.save(updated)
    state = updated
  }

  private var selectedRegistration: Registration? {
    state.registrations.first { $0.clientID == state.activeID }
  }

  private static let tokenURL = URL(string: "https://auth.openai.com/api/accounts/oauth/token")!
  private static let jwksURL = URL(string: "https://auth.openai.com/.well-known/jwks.json")!
  private static let terminalRefreshCodes: Set<String> = [
    "invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
    "refresh_token_invalidated", "refresh_token_reused",
  ]

}
