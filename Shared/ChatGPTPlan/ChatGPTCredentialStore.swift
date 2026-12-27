import Foundation
import Security
import Darwin
import CryptoKit

/// Holds an exclusive local-runtime lease while credentials can be refreshed.
final class CredentialLease: Sendable {

  private let descriptor: Int32

  init(service: String) throws {
    let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
      .appendingPathComponent("ChatGPTPlan", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let name = Data(SHA256.hash(data: Data(service.utf8))).base64URL
    let descriptor = open(directory.appendingPathComponent("\(name).lock").path, O_CREAT | O_RDWR, 0o600)
    guard descriptor >= 0 else { throw ChatGPTPlanError("Could not open the local credential lease.") }
    guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
      close(descriptor)
      throw ChatGPTPlanError("Another app process is using these ChatGPT credentials.")
    }
    self.descriptor = descriptor
  }

  deinit {
    flock(descriptor, LOCK_UN)
    close(descriptor)
  }

}

struct ChatGPTCredentialStore: Sendable {

  private static var accessibility: CFString {
    #if os(iOS)
      // A refresh started during playback can rotate its token after the device locks.
      kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    #else
      kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    #endif
  }

  let service: String

  func load() throws -> CredentialState {
    var query = key
    query[kSecReturnData] = true
    query[kSecMatchLimit] = kSecMatchLimitOne
    #if os(iOS)
      query[kSecReturnAttributes] = true
    #endif
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecItemNotFound {
      let initial = CredentialState(hostID: "urn:uuid:\(UUID().uuidString.lowercased())")
      try save(initial)
      return initial
    }
    #if os(iOS)
      let attributes = item as? [CFString: Any]
      let data = attributes?[kSecValueData] as? Data
    #else
      let data = item as? Data
    #endif
    guard status == errSecSuccess, let data else {
      throw ChatGPTPlanError("Keychain read failed (\(status)).")
    }
    let state = try JSONDecoder().decode(CredentialState.self, from: data)
    #if os(iOS)
      if (attributes?[kSecAttrAccessible] as? String) != (Self.accessibility as String) {
        let status = SecItemUpdate(key as CFDictionary, [kSecAttrAccessible: Self.accessibility] as CFDictionary)
        guard status == errSecSuccess else {
          throw ChatGPTPlanError("Could not update ChatGPT Keychain accessibility (\(status)).")
        }
      }
    #endif
    return state
  }

  func save(_ state: CredentialState) throws {
    let data = try JSONEncoder().encode(state)
    let status = SecItemUpdate(key as CFDictionary, [kSecValueData: data] as CFDictionary)
    if status == errSecItemNotFound {
      var item = key
      item[kSecValueData] = data
      item[kSecAttrAccessible] = Self.accessibility
      guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
        throw ChatGPTPlanError("Keychain write failed.")
      }
    } else if status != errSecSuccess {
      throw ChatGPTPlanError("Keychain update failed (\(status)).")
    }
  }

  private var key: [CFString: Any] {
    [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "local-host"]
  }

}

struct CredentialState: Codable, Sendable {

  let hostID: String
  var registrations: [Registration] = []
  var activeID: String?
  var pendingClientID: String?

}

struct Registration: Codable, Sendable {

  let clientID: String
  let subject: String
  let email: String?
  var tokens: Tokens?
  var pendingRefresh: PendingRefresh?

  var latestRefreshToken: String? {
    pendingRefresh?.tokens.refreshToken ?? tokens?.refreshToken
  }

}

struct PendingRefresh: Codable, Sendable {
  let tokens: Tokens
  let receivedAt: Date
}

struct Tokens: Codable, Sendable {

  let accessToken: String
  let refreshToken: String?
  let idToken: String?
  let scopes: [String]
  let expiresAt: Date
  var nonce: String? = nil

  var canInfer: Bool {
    Set(["resource.invoke", "chatgpt.tokens.use.direct"]).isSubset(of: Set(scopes))
  }

}

struct TokenResponse: Decodable, Sendable {

  let access_token: String
  let refresh_token: String?
  let id_token: String?
  let token_type: String
  let expires_in: Double
  let scope: String?

  func tokens(previous: Tokens? = nil, now: Date = Date(), nonce: String? = nil) throws -> Tokens {
    guard token_type.lowercased() == "bearer", !access_token.isEmpty, expires_in > 0 else {
      throw ChatGPTPlanError("Invalid token response.")
    }
    let scopes = scope.map { $0.split(separator: " ").map(String.init) } ?? previous?.scopes
    guard let scopes else {
      throw ChatGPTPlanError("Token response omitted granted scopes.")
    }
    return Tokens(
      accessToken: access_token,
      refreshToken: refresh_token ?? previous?.refreshToken,
      idToken: id_token ?? previous?.idToken,
      scopes: scopes,
      expiresAt: now.addingTimeInterval(expires_in),
      nonce: nonce ?? previous?.nonce
    )
  }

}
