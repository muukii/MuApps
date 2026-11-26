import Foundation
import Testing
@testable import ChatGPTPlan

struct StreamingTests {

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
