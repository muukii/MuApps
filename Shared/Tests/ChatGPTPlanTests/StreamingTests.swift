import Foundation
import Testing
@testable import ChatGPTPlan

struct StreamingTests {

  private actor Recorder {
    var updates: [String] = []

    func record(_ update: ChatGPTInferenceClient.Update) {
      switch update {
      case .headers: break
      case .format(.eventStream): updates.append("SSE")
      case .format(.json): updates.append("JSON")
      case .text(let text): updates.append(text)
      case .completed(let usage): updates.append("completed \(usage?.totalTokens ?? 0)")
      }
    }
  }

  private func consume(_ body: String, contentType: String?, status: Int = 200, into recorder: Recorder) async throws {
    let response = HTTPURLResponse(
      url: URL(string: "https://example.invalid/responses")!,
      statusCode: status,
      httpVersion: nil,
      headerFields: contentType.map { ["Content-Type": $0] }
    )!
    let (bytes, continuation) = AsyncStream<UInt8>.makeStream()
    for byte in body.utf8 { continuation.yield(byte) }
    continuation.finish()
    try await ChatGPTInferenceClient.consume(bytes, response: response) { await recorder.record($0) }
  }

  @Test(arguments: ["text/event-stream; charset=utf-8", "application/json", "text/plain", nil])
  func streamsAccordingToBody(contentType: String?) async throws {
    let recorder = Recorder()
    let body = """
      : keepalive

      event: response.output_text.delta
      data: {"type":"response.output_text.delta","delta":"字幕"}

      data: {"type":"response.output_text.delta","delta":"解説"}

      data: {"type":"response.completed","response":{"usage":{"total_tokens":5}}}


      """
    try await consume(body, contentType: contentType, into: recorder)
    #expect(await recorder.updates == ["SSE", "字幕", "解説", "completed 5"])
  }

  @Test func completeResponseUsesOnlyAssistantContent() async throws {
    let recorder = Recorder()
    let body = """

      {"object":"response","status":"completed","usage":{"total_tokens":8},"output":[
        {"type":"reasoning"},
        {"type":"message","role":"user","content":[{"type":"output_text","text":"private"}]},
        {"type":"message","role":"assistant","content":[
          {"type":"output_text","text":"日本"},
          {"type":"output_text","text":"語"}
        ]}
      ]}
      """
    try await consume(body, contentType: "application/json; charset=utf-8", into: recorder)
    #expect(await recorder.updates == ["JSON", "日本語", "completed 8"])
  }

  @Test(arguments: [
    "<html>private</html>",
    "{",
    #"{"object":"response","status":"completed","output":[]}"#,
    #"{"object":"response","status":"incomplete","output":[{"type":"message","role":"assistant","content":[{"type":"output_text","text":"partial"}]}]}"#,
    #"{"error":{"code":"private","message":"private"}}"#,
  ])
  func rejectsUnexpectedBodyWithoutExposingIt(body: String) async throws {
    let recorder = Recorder()
    do {
      try await consume(body, contentType: nil, into: recorder)
      Issue.record("Unexpected success")
    } catch let error as ChatGPTPlanError {
      #expect(!error.localizedDescription.contains("private"))
    }
    #expect(await recorder.updates == (body.hasPrefix("{") ? ["JSON"] : []))
  }

  @Test func preservesErrorsAndRejectsTruncatedStreams() async throws {
    let recorder = Recorder()
    let failure = #"{"error":{"code":"rate_limit_exceeded","message":"private"}}"#
    do {
      try await consume(failure, contentType: "application/json", into: recorder)
      Issue.record("Unexpected success")
    } catch let error as ChatGPTPlanError {
      #expect(error.localizedDescription.contains("rate_limit_exceeded"))
      #expect(!error.localizedDescription.contains("private"))
    }
    do {
      try await consume(failure, contentType: "application/json", status: 429, into: recorder)
      Issue.record("Unexpected success")
    } catch let error as HTTPFailure {
      #expect(error.status == 429)
      #expect(error.code == "rate_limit_exceeded")
    }
    let truncated = "data: {\"type\":\"response.output_text.delta\",\"delta\":\"partial\"}\n\n"
    await #expect(throws: ChatGPTPlanError.self) {
      try await consume(truncated, contentType: "application/json", into: recorder)
    }
    #expect(await recorder.updates == ["JSON", "SSE", "partial"])
  }

  @Test func incrementalUTF8AndLineEndings() throws {
    for ending in ["\n", "\r\n", "\r"] {
      let input = ": keepalive\(ending)event: example\(ending)data: 日本\(ending)data: 語\(ending)\(ending)"
      var parser = ServerSentEventParser()
      var events: [ServerSentEventParser.Event] = []
      for byte in input.utf8 {
        if let event = try parser.consume(byte) { events.append(event) }
      }
      #expect(events.count == 1)
      #expect(events.first?.name == "example")
      #expect(events.first?.data == "日本\n語")
    }
  }

  @Test func requiresCompletionAfterTextAndDone() throws {
    var state = ResponseStreamState()
    _ = try state.receive(.init(name: nil, data: #"{"type":"response.output_text.delta","delta":"partial"}"#))
    _ = try state.receive(.init(name: nil, data: "[DONE]"))
    #expect(throws: (any Error).self) { try state.finish() }
    _ = try state.receive(.init(name: nil, data: #"{"type":"response.completed","response":{"usage":{"input_tokens":3,"output_tokens":2,"total_tokens":5}}}"#))
    try state.finish()
  }

  @Test func rejectsLateFailureIncompleteAndError() {
    for type in ["response.failed", "response.incomplete", "error"] {
      var state = ResponseStreamState()
      #expect(throws: (any Error).self) {
        try state.receive(.init(name: nil, data: "{\"type\":\"\(type)\"}"))
      }
    }
  }

  @Test func documentedRequestContract() throws {
    let request = try ChatGPTInferenceClient.request(
      token: "synthetic-fixture", model: "catalog-slug", input: "hello", instructions: "explain"
    )
    let data = try #require(request.httpBody)
    let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-fixture")
    #expect(body["store"] as? Bool == false)
    #expect(body["stream"] as? Bool == true)
    #expect(body["input"] as? [[String: String]] == [["role": "user", "content": "hello"]])
    #expect(body["instructions"] as? String == "explain")
    #expect(Set(body.keys) == Set(["model", "input", "store", "stream", "instructions"]))
  }

}
