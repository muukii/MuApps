import Foundation

public struct ChatGPTModelClient: Sendable {

  public struct Model: Decodable, Identifiable, Sendable {
    public let slug: String
    public let displayName: String
    let visibility: String
    public var id: String { slug }

    private enum CodingKeys: String, CodingKey {
      case slug, visibility
      case displayName = "display_name"
    }
  }

  public init() {}

  public func models(account: ChatGPTAccountSession, accountID: String) async throws -> [Model] {
    var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
    request.setValue("Bearer \(try await account.accessToken(for: accountID))", forHTTPHeaderField: "Authorization")
    return try await models(request)
  }

  func models(_ request: URLRequest, session: URLSession = HTTPClient.session) async throws -> [Model] {
    struct Catalog: Decodable { let models: [Model] }
    let data = try await HTTPClient.data(request, session: session)
    return try JSONDecoder().decode(Catalog.self, from: data).models.filter { $0.visibility == "list" }
  }

}

public struct ChatGPTInferenceClient: Sendable {

  public struct Usage: Decodable, Sendable {
    public let inputTokens: Int?
    public let outputTokens: Int?
    public let totalTokens: Int?

    private enum CodingKeys: String, CodingKey {
      case inputTokens = "input_tokens"
      case outputTokens = "output_tokens"
      case totalTokens = "total_tokens"
    }
  }

  public enum ResponseFormat: Sendable {
    case eventStream
    case json
  }

  public enum Update: Sendable {
    case format(ResponseFormat)
    case text(String)
    case completed(Usage?)
    case headers([String: String])
  }

  public init() {}

  public func stream(
    account: ChatGPTAccountSession,
    accountID: String,
    model: String,
    input: String,
    instructions: String? = nil,
    onUpdate: @Sendable (Update) async -> Void
  ) async throws {
    let token = try await account.accessToken(for: accountID)
    let request = try Self.request(token: token, model: model, input: input, instructions: instructions)
    // A request-scoped ephemeral session lets completion and cancellation close its stream.
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 120
    let session = URLSession(configuration: configuration, delegate: RejectRedirects(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let (bytes, response) = try await session.bytes(for: request)
    try await Self.consume(bytes, response: response, onUpdate: onUpdate)
  }

  static func consume<Bytes: AsyncSequence>(
    _ bytes: Bytes,
    response: URLResponse,
    onUpdate: @Sendable (Update) async -> Void
  ) async throws where Bytes.Element == UInt8 {
    guard let http = response as? HTTPURLResponse else {
      throw ChatGPTPlanError("Invalid streaming HTTP response.")
    }
    var headers: [String: String] = [:]
    for (key, value) in http.allHeaderFields {
      let key = String(describing: key).lowercased()
      if key.hasPrefix("x-ratelimit-") || key == "retry-after" || key == "x-request-id" {
        headers[key] = String(describing: value)
      }
    }
    await onUpdate(.headers(headers))
    if !(200..<300).contains(http.statusCode) {
      var body = Data()
      for try await byte in bytes {
        try Task.checkCancellation()
        body.append(byte)
        if body.count >= 65_536 { break }
      }
      try HTTPClient.check(response, data: body)
    }
    // The Content-Type can be missing or disagree with the body. Inspect the same
    // response so a second request never consumes the user's plan allowance.
    var json = Data()
    var parser = ServerSentEventParser()
    var state = ResponseStreamState()
    var format: ResponseFormat?
    for try await byte in bytes {
      try Task.checkCancellation()
      if format == nil {
        switch byte {
        case 9, 10, 13, 32:
          continue
        case UInt8(ascii: "{"):
          format = .json
        case UInt8(ascii: "<"):
          throw ChatGPTPlanError("ChatGPT returned an unexpected page. Check your connection and try again.")
        default:
          format = .eventStream
        }
        if let format { await onUpdate(.format(format)) }
      }
      if case .json = format {
        guard json.count < 4_194_304 else {
          throw ChatGPTPlanError("ChatGPT response exceeded the 4 MiB limit.")
        }
        json.append(byte)
        continue
      }
      guard let event = try parser.consume(byte) else { continue }
      switch try state.receive(event) {
      case .text(let text):
        await onUpdate(.text(text))
      case .completed(let usage):
        await onUpdate(.completed(usage))
        try state.finish()
        return
      case .ignored:
        break
      }
    }
    try Task.checkCancellation()
    if !json.isEmpty {
      let result = try InferenceResponse.decode(json)
      await onUpdate(.text(result.text))
      await onUpdate(.completed(result.usage))
      return
    }
    try state.finish()
  }

  static func request(token: String, model: String, input: String, instructions: String?) throws -> URLRequest {
    var body: [String: Any] = [
      "model": model,
      "input": [["role": "user", "content": input]],
      "store": false,
      "stream": true,
    ]
    body["instructions"] = instructions
    var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
    request.httpMethod = "POST"
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    return request
  }

}

private struct InferenceResponse: Decodable {
  struct Failure: Decodable { let code: String? }
  struct Item: Decodable {
    let type: String
    let role: String?
    let content: [Part]?

    struct Part: Decodable {
      let type: String
      let text: String?
      let refusal: String?
    }
  }

  let object: String?
  let status: String?
  let error: Failure?
  let output: [Item]?
  let usage: ChatGPTInferenceClient.Usage?

  static func decode(_ body: Data) throws -> (text: String, usage: ChatGPTInferenceClient.Usage?) {
    guard let response = try? JSONDecoder().decode(Self.self, from: body) else {
      throw ChatGPTPlanError("ChatGPT returned an unreadable response. Try again.")
    }
    if let error = response.error {
      throw ChatGPTPlanError("Inference ended with \(SafeDiagnostic.code(error.code ?? "error")).")
    }
    guard response.object == "response", response.status == "completed", let output = response.output else {
      throw ChatGPTPlanError("ChatGPT didn’t return a complete answer. Try again.")
    }
    let text = output.filter { $0.type == "message" && $0.role == "assistant" }
      .flatMap { $0.content ?? [] }
      .compactMap { part in
        switch part.type {
        case "output_text": part.text
        case "refusal": part.refusal
        default: nil
        }
      }.joined()
    guard !text.isEmpty else {
      throw ChatGPTPlanError("ChatGPT returned no text. Try again.")
    }
    return (text, response.usage)
  }
}
