import Foundation

struct ServerSentEventParser {

  struct Event {
    let name: String?
    let data: String
  }

  private var line = Data()
  private var name: String?
  private var dataLines: [String] = []
  private var size = 0
  private var previousCR = false
  private var firstLine = true

  mutating func consume(_ byte: UInt8) throws -> Event? {
    if byte == 10, previousCR {
      previousCR = false
      return nil
    }
    previousCR = byte == 13
    guard byte == 10 || byte == 13 else {
      line.append(byte)
      size += 1
      guard size < 4_194_304 else {
        throw ChatGPTPlanError("SSE event exceeded the 4 MiB limit.")
      }
      return nil
    }
    guard var value = String(data: line, encoding: .utf8) else {
      throw ChatGPTPlanError("Invalid UTF-8 in SSE stream.")
    }
    line.removeAll(keepingCapacity: true)
    if firstLine {
      firstLine = false
      if value.hasPrefix("\u{feff}") { value.removeFirst() }
    }
    if value.isEmpty {
      defer {
        name = nil
        dataLines.removeAll(keepingCapacity: true)
        size = 0
      }
      guard !dataLines.isEmpty else { return nil }
      return Event(name: name, data: dataLines.joined(separator: "\n"))
    }
    if value.hasPrefix(":") { return nil }
    let fields = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
    var content = fields.count > 1 ? String(fields[1]) : ""
    if content.hasPrefix(" ") { content.removeFirst() }
    switch fields[0] {
    case "event": name = content
    case "data": dataLines.append(content)
    default: break
    }
    return nil
  }

}

/// Requires response.completed, including when EOF follows partial text.
struct ResponseStreamState {

  enum Update {
    case text(String)
    case completed(ChatGPTInferenceClient.Usage?)
    case ignored
  }

  private(set) var completed = false

  mutating func receive(_ event: ServerSentEventParser.Event) throws -> Update {
    guard event.data != "[DONE]" else { return .ignored }
    struct Payload: Decodable {
      let type: String
      let delta: String?
      let response: Response?
      let code: String?
      struct Response: Decodable {
        let usage: ChatGPTInferenceClient.Usage?
        let error: Failure?
        struct Failure: Decodable { let code: String? }
      }
    }
    let payload = try JSONDecoder().decode(Payload.self, from: Data(event.data.utf8))
    switch payload.type {
    case "response.output_text.delta":
      return .text(payload.delta ?? "")
    case "response.refusal.delta":
      return .text(payload.delta ?? "")
    case "response.completed":
      completed = true
      return .completed(payload.response?.usage)
    case "response.failed", "response.incomplete", "error":
      let code = payload.response?.error?.code ?? payload.code ?? payload.type
      throw ChatGPTPlanError("Inference ended with \(SafeDiagnostic.code(code)).")
    default:
      return .ignored
    }
  }

  func finish() throws {
    guard completed else {
      throw ChatGPTPlanError("Stream ended without response.completed. Partial output is unconfirmed.")
    }
  }

}

enum SafeDiagnostic {

  static let codes: Set<String> = [
    "invalid_grant", "invalid_client", "invalid_refresh_token", "token_expired", "refresh_token_expired",
    "refresh_token_invalidated", "refresh_token_reused", "invalid_api_key", "temporarily_unavailable",
    "subscription_sharing_user_not_eligible", "subscription_sharing_usage_limit_exceeded",
    "subscription_sharing_usage_unavailable", "subscription_sharing_unsupported_capability",
    "subscription_sharing_route_not_supported", "subscription_sharing_invalid_user",
    "chatpass_v2_scope_not_authorized", "chatpass_v2_invalid_authorization_context",
    "subscription_sharing_user_unavailable", "model_not_found", "rate_limit_exceeded",
    "insufficient_quota", "response.failed", "response.incomplete", "error", "access_denied",
  ]

  static func code(_ value: String) -> String {
    codes.contains(value) ? value : "unclassified_error"
  }

}
