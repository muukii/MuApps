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

  public enum Update: Sendable {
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
        body.append(byte)
        if body.count >= 65_536 { break }
      }
      try HTTPClient.check(response, data: body)
    }
    guard http.value(forHTTPHeaderField: "Content-Type")?.lowercased().hasPrefix("text/event-stream") == true else {
      throw ChatGPTPlanError("Expected a text/event-stream response.")
    }
    var parser = ServerSentEventParser()
    var state = ResponseStreamState()
    for try await byte in bytes {
      try Task.checkCancellation()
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
