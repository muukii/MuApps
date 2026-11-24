import Foundation

enum HTTPClient {

  static let session = URLSession(
    configuration: .ephemeral, delegate: RejectRedirects(), delegateQueue: nil
  )

  static func data(_ request: URLRequest, session: URLSession = session) async throws -> Data {
    let (data, response) = try await session.data(for: request)
    try check(response, data: data)
    return data
  }

  static func check(_ response: URLResponse, data: Data = Data()) throws {
    guard let http = response as? HTTPURLResponse else {
      throw ChatGPTPlanError("Invalid HTTP response.")
    }
    guard (200..<300).contains(http.statusCode) else {
      // Log only allowlisted machine codes. Remote descriptions can echo credentials.
      let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
      let nested = object?["error"] as? [String: Any]
      let code = (nested?["code"] as? String) ?? (object?["error"] as? String) ?? "unclassified"
      let safeCode = SafeDiagnostic.code(code)
      throw HTTPFailure(status: http.statusCode, code: safeCode)
    }
  }

  static func postForm(_ url: URL, fields: [String: String]) -> URLRequest {
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = OAuthUtilities.form(fields)
    return request
  }

}

final class RejectRedirects: NSObject, URLSessionTaskDelegate, Sendable {

  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }

}

public struct HTTPFailure: LocalizedError, Sendable {

  public let status: Int
  public let code: String

  public var errorDescription: String? {
    "ChatGPT returned HTTP \(status) (\(code))."
  }

}
