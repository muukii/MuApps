import Foundation
import Security

struct IDTokenValidator {

  enum Rejection: LocalizedError {
    case missingToken
    case malformedToken
    case unsupportedHeader
    case invalidSignature
    case invalidClaims
    case subjectMismatch
    case nonceMismatch

    var errorDescription: String? {
      switch self {
      case .missingToken: "The pending session is missing its ID token."
      case .malformedToken: "Malformed ID token."
      case .unsupportedHeader: "Unsupported ID-token header."
      case .invalidSignature: "ID-token signature validation failed."
      case .invalidClaims: "ID-token issuer, audience, or expiry validation failed."
      case .subjectMismatch: "Refreshed identity changed."
      case .nonceMismatch: "ID-token nonce mismatch."
      }
    }
  }

  struct Claims: Decodable {
    let iss: String
    let sub: String
    let aud: Audience
    let exp: Double
    let nonce: String?
    let email: String?
    let azp: String?
  }

  enum Audience: Decodable {
    case one(String)
    case many([String])

    init(from decoder: any Decoder) throws {
      let container = try decoder.singleValueContainer()
      if let string = try? container.decode(String.self) {
        self = .one(string)
      } else {
        self = .many(try container.decode([String].self))
      }
    }

    var values: [String] {
      switch self {
      case .one(let value): [value]
      case .many(let values): values
      }
    }
  }

  struct KeySet: Decodable {
    let keys: [Key]
  }

  struct Key: Decodable {
    let kid: String
    let kty: String
    let n: String
    let e: String
    let alg: String?
    let use: String?
  }

  static func validate(
    _ token: String,
    clientID: String,
    nonce: String?,
    jwks: Data,
    now: Date = Date()
  ) throws -> Claims {
    struct Header: Decodable {
      let alg: String
      let kid: String
    }
    let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 3,
      let headerData = Data(base64URL: parts[0]),
      let claimsData = Data(base64URL: parts[1]),
      let signature = Data(base64URL: parts[2])
    else {
      throw Rejection.malformedToken
    }
    let decoder = JSONDecoder()
    guard let header = try? decoder.decode(Header.self, from: headerData), header.alg == "RS256" else {
      throw Rejection.unsupportedHeader
    }
    let keys = try decoder.decode(KeySet.self, from: jwks)
    guard let key = keys.keys.first(where: { $0.kid == header.kid && $0.kty == "RSA" }),
      key.alg == nil || key.alg == "RS256",
      key.use == nil || key.use == "sig",
      let modulus = Data(base64URL: key.n), let exponent = Data(base64URL: key.e)
    else {
      throw ChatGPTPlanError("Unsupported ID-token signing key.")
    }
    let publicDER = der(0x30, derInteger(modulus) + derInteger(exponent))
    var error: Unmanaged<CFError>?
    guard let publicKey = SecKeyCreateWithData(publicDER as CFData, [
      kSecAttrKeyType: kSecAttrKeyTypeRSA,
      kSecAttrKeyClass: kSecAttrKeyClassPublic,
    ] as CFDictionary, &error) else {
      throw ChatGPTPlanError("Invalid ID-token signing key.")
    }
    guard SecKeyVerifySignature(
      publicKey, .rsaSignatureMessagePKCS1v15SHA256,
      Data("\(parts[0]).\(parts[1])".utf8) as CFData, signature as CFData, &error
    ) else {
      throw Rejection.invalidSignature
    }
    guard let claims = try? decoder.decode(Claims.self, from: claimsData),
      claims.iss == "https://auth.openai.com", !claims.sub.isEmpty,
      claims.aud.values.contains(clientID), claims.exp > now.timeIntervalSince1970,
      claims.aud.values.count == 1 || claims.azp == clientID,
      claims.azp == nil || claims.azp == clientID
    else {
      throw Rejection.invalidClaims
    }
    if let nonce, claims.nonce != nonce {
      throw Rejection.nonceMismatch
    }
    return claims
  }

  private static func derInteger(_ data: Data) -> Data {
    var bytes = Data(data.drop(while: { $0 == 0 }))
    if bytes.first.map({ $0 & 0x80 != 0 }) == true {
      bytes.insert(0, at: 0)
    }
    return der(0x02, bytes)
  }

  private static func der(_ tag: UInt8, _ data: Data) -> Data {
    if data.count < 128 {
      return Data([tag, UInt8(data.count)]) + data
    }
    var length = data.count
    var bytes: [UInt8] = []
    while length > 0 {
      bytes.insert(UInt8(length & 255), at: 0)
      length >>= 8
    }
    return Data([tag, 0x80 | UInt8(bytes.count)] + bytes) + data
  }

}
