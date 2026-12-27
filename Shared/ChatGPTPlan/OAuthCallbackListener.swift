import Foundation
import Network

actor OAuthCallbackListener {

  private let listener: NWListener
  private let expectedState: String
  private var result: Result<URL, any Error>?
  private var callbackContinuation: CheckedContinuation<URL, any Error>?
  private var startContinuation: CheckedContinuation<URL, any Error>?
  private var connections: [UUID: NWConnection] = [:]

  init(state: String) throws {
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    self.listener = try NWListener(using: parameters)
    self.expectedState = state
  }

  func start() async throws -> URL {
    try Task.checkCancellation()
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        startContinuation = continuation
        listener.stateUpdateHandler = { state in
          Task { await self.stateChanged(state) }
        }
        listener.newConnectionHandler = { connection in
          Task { await self.accept(connection) }
        }
        listener.start(queue: .global(qos: .userInitiated))
      }
    } onCancel: {
      Task { await self.cancel() }
    }
  }

  func callback() async throws -> URL {
    try Task.checkCancellation()
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        if let result {
          continuation.resume(with: result)
        } else {
          callbackContinuation = continuation
        }
      }
    } onCancel: {
      Task { await self.cancel() }
    }
  }

  func cancel() {
    finish(.failure(CancellationError()))
  }

  private func stateChanged(_ state: NWListener.State) {
    switch state {
    case .ready:
      if let port = listener.port {
        startContinuation?.resume(returning: URL(string: "http://127.0.0.1:\(port.rawValue)/auth/callback")!)
        startContinuation = nil
      }
    case .failed:
      finish(.failure(ChatGPTPlanError("Could not start the loopback callback listener.")))
    default:
      break
    }
  }

  private func accept(_ connection: NWConnection) {
    guard result == nil, connections.count < 8 else {
      connection.cancel()
      return
    }
    let id = UUID()
    connections[id] = connection
    connection.start(queue: .global(qos: .userInitiated))
    read(connection, id: id, accumulated: Data())
    Task {
      try? await Task.sleep(for: .seconds(10))
      close(id)
    }
  }

  private func read(_ connection: NWConnection, id: UUID, accumulated: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, done, error in
      Task {
        await self.received(connection, id: id, accumulated: accumulated, data: data, done: done || error != nil)
      }
    }
  }

  private func received(_ connection: NWConnection, id: UUID, accumulated: Data, data: Data?, done: Bool) {
    let bytes = accumulated + (data ?? Data())
    guard bytes.count <= 16_384 else {
      close(id)
      return
    }
    guard let text = String(data: bytes, encoding: .utf8), text.contains("\r\n\r\n") else {
      if done {
        close(id)
      } else {
        read(connection, id: id, accumulated: bytes)
      }
      return
    }
    let firstLine = text.components(separatedBy: "\r\n")[0].split(separator: " ")
    guard firstLine.count == 3, firstLine[0] == "GET",
      firstLine[1].hasPrefix("/auth/callback?"),
      let port = listener.port,
      let url = URL(string: "http://127.0.0.1:\(port.rawValue)\(firstLine[1])"),
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
      query.filter({ $0.name == "state" }).count == 1,
      query.first(where: { $0.name == "state" })?.value == expectedState
    else {
      reply(connection, id: id, status: "400 Bad Request", text: "Invalid callback.")
      return
    }
    reply(connection, id: id, status: "200 OK", text: "Return to the app to continue.")
    finish(.success(url), keeping: id)
  }

  private func reply(_ connection: NWConnection, id: UUID, status: String, text: String) {
    let body = Data(text.utf8)
    let header = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
    connection.send(content: Data(header.utf8) + body, completion: .contentProcessed { _ in
      Task { await self.close(id) }
    })
  }

  private func close(_ id: UUID) {
    connections.removeValue(forKey: id)?.cancel()
  }

  private func finish(_ result: Result<URL, any Error>, keeping connectionID: UUID? = nil) {
    guard self.result == nil else { return }
    self.result = result
    listener.cancel()
    listener.stateUpdateHandler = nil
    listener.newConnectionHandler = nil
    for id in Array(connections.keys) where id != connectionID {
      close(id)
    }
    if case .failure(let error) = result {
      startContinuation?.resume(throwing: error)
      startContinuation = nil
    }
    callbackContinuation?.resume(with: result)
    callbackContinuation = nil
  }

}
