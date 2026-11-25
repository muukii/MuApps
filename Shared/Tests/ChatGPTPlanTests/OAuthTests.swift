import Foundation
import Security
import Testing
@testable import ChatGPTPlan

struct OAuthTests {

  @Test func pkceRFC7636Vector() {
    #expect(OAuthUtilities.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
  }

  @Test func randomAndFormEncoding() throws {
    let first = try OAuthUtilities.random()
    #expect(first.count == 43)
    #expect(first != (try OAuthUtilities.random()))
    #expect(String(data: OAuthUtilities.form(["value": "a+b &c/日本"]), encoding: .utf8) == "value=a%2Bb%20%26c%2F%E6%97%A5%E6%9C%AC")
  }

  @Test func validatesCallbacks() throws {
    let valid = URL(string: "http://127.0.0.1:1455/auth/callback?state=expected&code=fixture&client_id=oaiapp_test")!
    let result = try OAuthUtilities.callback(valid, state: "expected", clientID: nil)
    #expect(result.clientID == "oaiapp_test")
    #expect(throws: (any Error).self) { try OAuthUtilities.callback(valid, state: "wrong", clientID: nil) }
    #expect(throws: (any Error).self) { try OAuthUtilities.callback(valid, state: "expected", clientID: "other") }
    for query in [
      "state=expected&error=access_denied",
      "state=expected&code=fixture",
      "state=expected&state=expected&code=fixture&client_id=oaiapp_test",
      "state=expected&code=fixture&client_id=dynamic_agent_client",
    ] {
      let invalid = URL(string: "http://127.0.0.1:1455/auth/callback?\(query)")!
      #expect(throws: (any Error).self) { try OAuthUtilities.callback(invalid, state: "expected", clientID: nil) }
    }
  }

  @Test func loopbackIgnoresWrongStateAndReceivesValidCallback() async throws {
    let listener = try OAuthCallbackListener(state: "expected")
    let callback = try await listener.start()
    let invalid = URL(string: callback.absoluteString + "?state=wrong&code=fixture")!
    let (_, rejected) = try await URLSession.shared.data(from: invalid)
    #expect((rejected as? HTTPURLResponse)?.statusCode == 400)
    let valid = URL(string: callback.absoluteString + "?state=expected&code=fixture&client_id=oaiapp_test")!
    let (_, accepted) = try await URLSession.shared.data(from: valid)
    #expect((accepted as? HTTPURLResponse)?.statusCode == 200)
    #expect(try await listener.callback() == valid)
  }

  @Test func loopbackCancellation() async throws {
    let listener = try OAuthCallbackListener(state: "fixture")
    _ = try await listener.start()
    let task = Task { try await listener.callback() }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    await listener.cancel()
  }

  @Test func verifiesSignatureAndClaims() throws {
    let fixture = try IDTokenFixture()
    let valid = try fixture.token()
    #expect(try IDTokenValidator.validate(valid, clientID: "oaiapp_test", nonce: "nonce", jwks: fixture.jwks).sub == "test-subject")
    for invalid in [try fixture.token(nonce: "wrong"), try fixture.token(audience: "wrong"), try fixture.token(expiry: 1)] {
      #expect(throws: (any Error).self) {
        try IDTokenValidator.validate(invalid, clientID: "oaiapp_test", nonce: "nonce", jwks: fixture.jwks)
      }
    }
    let parts = valid.split(separator: ".")
    let tampered = "\(parts[0]).\(Data(#"{"sub":"tampered"}"#.utf8).base64URL).\(parts[2])"
    #expect(throws: (any Error).self) {
      try IDTokenValidator.validate(tampered, clientID: "oaiapp_test", nonce: "nonce", jwks: fixture.jwks)
    }
  }

}

struct IDTokenFixture {

  private let privateKey: SecKey
  let jwks: Data

  init() throws {
    let privateKey = try #require(SecKeyCreateRandomKey([
      kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048,
    ] as CFDictionary, nil))
    let publicKey = try #require(SecKeyCopyPublicKey(privateKey))
    let external = try #require(SecKeyCopyExternalRepresentation(publicKey, nil)) as Data
    // Decode the generated PKCS#1 sequence into its modulus and exponent.
    var offset = 1
    func length() -> Int {
      let first = Int(external[offset])
      offset += 1
      if first < 128 { return first }
      var value = 0
      for _ in 0..<(first & 127) {
        value = value * 256 + Int(external[offset])
        offset += 1
      }
      return value
    }
    _ = length()
    offset += 1
    let modulusLength = length()
    let modulus = external.subdata(in: offset..<(offset + modulusLength))
    offset += modulusLength + 1
    let exponentLength = length()
    let exponent = external.subdata(in: offset..<(offset + exponentLength))
    self.privateKey = privateKey
    self.jwks = try JSONSerialization.data(withJSONObject: ["keys": [[
      "kid": "fixture", "kty": "RSA", "alg": "RS256", "use": "sig",
      "n": modulus.base64URL, "e": exponent.base64URL,
    ]]])
  }

  func token(
    subject: String = "test-subject",
    nonce: String? = "nonce",
    audience: String = "oaiapp_test",
    expiry: Double = Date().addingTimeInterval(3600).timeIntervalSince1970
  ) throws -> String {
    let header = Data(#"{"alg":"RS256","kid":"fixture"}"#.utf8).base64URL
    var claims: [String: Any] = [
      "iss": "https://auth.openai.com", "sub": subject, "aud": audience, "exp": expiry,
    ]
    claims["nonce"] = nonce
    let payload = try JSONSerialization.data(withJSONObject: claims).base64URL
    let message = "\(header).\(payload)"
    let signature = try #require(SecKeyCreateSignature(privateKey, .rsaSignatureMessagePKCS1v15SHA256, Data(message.utf8) as CFData, nil)) as Data
    return "\(message).\(signature.base64URL)"
  }

}
