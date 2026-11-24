import Foundation
import os
import Security
import Testing
@testable import ChatGPTPlan

private final class TokenProtocol: URLProtocol, @unchecked Sendable {

  struct State {
    var requests = 0
    var status = 200
    var response = #"{"access_token":"new-fixture","refresh_token":"rotated-fixture","token_type":"Bearer","expires_in":3600}"#
  }

  static let fixture = OSAllocatedUnfairLock(initialState: State())

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    let state = Self.fixture.withLock {
      $0.requests += 1
      return $0
    }
    var body = state.response
    if request.url?.path == "/.well-known/openid-configuration" {
      body = #"{"revocation_endpoint":"https://auth.openai.com/api/accounts/oauth/revoke"}"#
    }
    let response = HTTPURLResponse(url: request.url!, statusCode: state.status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(body.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}

}

@Suite(.serialized)
struct TokenManagementTests {

  private func store() -> ChatGPTCredentialStore {
    ChatGPTCredentialStore(service: "app.muukii.experiments.chatgpt-plan.tests.\(UUID().uuidString)")
  }

  private func remove(_ store: ChatGPTCredentialStore) {
    SecItemDelete([
      kSecClass: kSecClassGenericPassword, kSecAttrService: store.service,
      kSecAttrAccount: "local-host",
    ] as CFDictionary)
  }

  private func expiredState(_ store: ChatGPTCredentialStore) throws -> CredentialState {
    var state = try store.load()
    state.activeID = "oaiapp_test"
    state.registrations = [Registration(
      clientID: "oaiapp_test", subject: "fixture-subject", email: nil,
      tokens: Tokens(
        accessToken: "expired-fixture", refreshToken: "old-fixture", idToken: nil,
        scopes: ["resource.invoke", "chatgpt.tokens.use.direct"], expiresAt: Date(timeIntervalSince1970: 1)
      )
    )]
    try store.save(state)
    return state
  }

  private func session(_ store: ChatGPTCredentialStore) throws -> ChatGPTAccountSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [TokenProtocol.self]
    return try ChatGPTAccountSession(store: store, session: URLSession(configuration: configuration))
  }

  @Test func stableHostAndCredentialRoundTrip() throws {
    let store = store()
    defer { remove(store) }
    let initial = try store.load()
    #expect(initial.hostID.hasPrefix("urn:uuid:"))
    #expect(try store.load().hostID == initial.hostID)
    let seeded = try expiredState(store)
    let loaded = try store.load()
    #expect(loaded.hostID == seeded.hostID)
    #expect(loaded.registrations.first?.tokens?.refreshToken == "old-fixture")
    #expect(loaded.registrations.first?.clientID == "oaiapp_test")
  }

  @Test func concurrentRefreshRotatesAndPersistsOnce() async throws {
    TokenProtocol.fixture.withLock { $0 = .init() }
    let store = store()
    defer { remove(store) }
    _ = try expiredState(store)
    let account = try session(store)
    try await withThrowingTaskGroup(of: String.self) { group in
      for _ in 0..<20 { group.addTask { try await account.accessToken() } }
      for try await token in group { #expect(token == "new-fixture") }
    }
    #expect(TokenProtocol.fixture.withLock { $0.requests } == 1)
    #expect(try store.load().registrations.first?.tokens?.refreshToken == "rotated-fixture")
    let restarted = try session(store)
    #expect(try await restarted.accessToken() == "new-fixture")
    #expect(TokenProtocol.fixture.withLock { $0.requests } == 1)
  }

  @Test func terminalRefreshErrorClearsTokensAndRetainsMapping() async throws {
    TokenProtocol.fixture.withLock {
      $0 = .init(requests: 0, status: 400, response: #"{"error":"invalid_grant"}"#)
    }
    let store = store()
    defer { remove(store) }
    let initial = try expiredState(store)
    let account = try session(store)
    await #expect(throws: (any Error).self) { try await account.accessToken() }
    let saved = try store.load()
    #expect(saved.registrations.first?.tokens == nil)
    #expect(saved.registrations.first?.clientID == "oaiapp_test")
    #expect(saved.hostID == initial.hostID)
  }

  @Test func refreshWithReducedScopesDoesNotReturnAccessToken() async throws {
    TokenProtocol.fixture.withLock {
      $0 = .init(response: #"{"access_token":"new-fixture","refresh_token":"rotated-fixture","token_type":"Bearer","expires_in":3600,"scope":"openid"}"#)
    }
    let store = store()
    defer { remove(store) }
    _ = try expiredState(store)
    let account = try session(store)
    await #expect(throws: ChatGPTPlanError.self) { try await account.accessToken() }
    #expect(try store.load().registrations.first?.tokens?.canInfer == false)
  }

  @Test func temporaryRefreshErrorPreservesCredentials() async throws {
    TokenProtocol.fixture.withLock {
      $0 = .init(requests: 0, status: 503, response: #"{"error":"temporarily_unavailable"}"#)
    }
    let store = store()
    defer { remove(store) }
    _ = try expiredState(store)
    let account = try session(store)
    await #expect(throws: (any Error).self) { try await account.accessToken() }
    #expect(try store.load().registrations.first?.tokens?.refreshToken == "old-fixture")
  }

  @Test func rejectsIdentityOnlyScope() async throws {
    let store = store()
    defer { remove(store) }
    var state = try expiredState(store)
    state.registrations[0].tokens = Tokens(accessToken: "fixture", refreshToken: nil, idToken: nil, scopes: ["openid"], expiresAt: Date().addingTimeInterval(3600))
    try store.save(state)
    let account = try session(store)
    await #expect(throws: ChatGPTPlanError.self) { try await account.accessToken() }
  }

  @Test func modelCatalogPreservesOrderAndFiltersVisibility() async throws {
    TokenProtocol.fixture.withLock {
      $0 = .init(response: """
        {"models":[
          {"slug":"first","display_name":"First","visibility":"list"},
          {"slug":"hidden","display_name":"Hidden","visibility":"hidden"},
          {"slug":"second","display_name":"Second","visibility":"list"}
        ]}
        """)
    }
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [TokenProtocol.self]
    let session = URLSession(configuration: configuration)
    let request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
    let models = try await ChatGPTModelClient().models(request, session: session)
    #expect(models.map(\.slug) == ["first", "second"])
    #expect(models.map(\.displayName) == ["First", "Second"])
  }

  @Test func rejectsRequestForAnAccountThatIsNoLongerSelected() async throws {
    let store = store()
    defer { remove(store) }
    _ = try expiredState(store)
    let account = try session(store)
    await #expect(throws: ChatGPTPlanError.self) {
      try await account.accessToken(for: "previous-account")
    }
    await #expect(throws: ChatGPTPlanError.self) {
      try await account.signOut(accountID: "previous-account")
    }
    await #expect(throws: ChatGPTPlanError.self) {
      try await account.signIn(accountID: "previous-account") { _ in
        Issue.record("Reauthorization must not open the browser for a different account.")
        return false
      }
    }
    #expect(try store.load().registrations.first?.tokens?.refreshToken == "old-fixture")
  }

  @Test func signOutRevokesAndRetainsHostAndRegistration() async throws {
    TokenProtocol.fixture.withLock { $0 = .init(response: "") }
    let store = store()
    defer { remove(store) }
    let initial = try expiredState(store)
    let account = try session(store)
    #expect(try await account.signOut(accountID: "oaiapp_test"))
    let saved = try store.load()
    #expect(saved.registrations.first?.tokens == nil)
    #expect(saved.hostID == initial.hostID)
    #expect(saved.registrations.first?.clientID == "oaiapp_test")
    #expect(TokenProtocol.fixture.withLock { $0.requests } == 2)
  }

  @Test func failedRevocationStillClearsLocalCredentials() async throws {
    TokenProtocol.fixture.withLock { $0 = .init(status: 400, response: #"{"error":"invalid_client"}"#) }
    let store = store()
    defer { remove(store) }
    _ = try expiredState(store)
    let account = try session(store)
    #expect(try await !account.signOut(accountID: "oaiapp_test"))
    #expect(try store.load().registrations.first?.tokens == nil)
  }

  @Test func signOutRevokesEvenWhenCallerIsCanceled() async throws {
    TokenProtocol.fixture.withLock { $0 = .init(response: "") }
    let store = store()
    defer { remove(store) }
    _ = try expiredState(store)
    let account = try session(store)
    let revoked = try await Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try await account.signOut(accountID: "oaiapp_test")
    }.value
    #expect(revoked)
    #expect(TokenProtocol.fixture.withLock { $0.requests } == 2)
    #expect(try store.load().registrations.first?.tokens == nil)
  }

}
