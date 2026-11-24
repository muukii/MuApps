import CryptoKit
import Foundation
import Security

public struct ChatGPTPlanError: LocalizedError, Sendable {

  private let message: String

  init(_ message: String) {
    self.message = message
  }

  public var errorDescription: String? { message }

}

enum OAuthUtilities {

  static let resource = "https://api.openai.com/v1"
  static let scopes = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"

  static func random() throws -> String {
    var bytes = [UInt8](repeating: 0, count: 32)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
      throw ChatGPTPlanError("Secure random generation failed.")
    }
    return Data(bytes).base64URL
  }

  static func challenge(_ verifier: String) -> String {
    Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
  }

  static func form(_ fields: [String: String]) -> Data {
    let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    return Data(fields.sorted { $0.key < $1.key }.map {
      "\($0.key.addingPercentEncoding(withAllowedCharacters: allowed)!)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed)!)"
    }.joined(separator: "&").utf8)
  }

  static func callback(_ url: URL, state: String, clientID: String?) throws -> (code: String, clientID: String) {
    guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
      components.path == "/auth/callback"
    else {
      throw ChatGPTPlanError("Unexpected callback path.")
    }
    let items = components.queryItems ?? []
    guard Set(items.map(\.name)).count == items.count else {
      throw ChatGPTPlanError("Duplicate callback parameters.")
    }
    let fields = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    guard fields["state"] == state else {
      throw ChatGPTPlanError("OAuth state mismatch.")
    }
    if fields["error"] != nil {
      throw ChatGPTPlanError("Authorization was declined or canceled.")
    }
    guard let code = fields["code"], !code.isEmpty,
      let issuedID = fields["client_id"] ?? clientID,
      !issuedID.isEmpty, issuedID != "dynamic_agent_client"
    else {
      throw ChatGPTPlanError("Registration callback is incomplete.")
    }
    if let clientID, clientID != issuedID {
      throw ChatGPTPlanError("Returning registration client ID changed.")
    }
    return (code, issuedID)
  }

}

extension Data {

  var base64URL: String {
    base64EncodedString().replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  init?(base64URL: String) {
    let value = base64URL.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    self.init(base64Encoded: value + String(repeating: "=", count: (4 - value.count % 4) % 4))
  }

}
