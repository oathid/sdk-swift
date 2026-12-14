import Foundation

@testable import OathID

/// A response of the mock transport.
struct MockResponse: Sendable {
  var status: Int
  var headers: [String: String] = [:]
  var body: Data = Data()

  static func json(_ status: Int, _ text: String, headers: [String: String] = [:]) -> MockResponse {
    var all = headers
    all["Content-Type"] = all["Content-Type"] ?? "application/json"
    return MockResponse(status: status, headers: all, body: Data(text.utf8))
  }

  static func problem(_ status: Int, code: String, extra: String = "", headers: [String: String] = [:])
    -> MockResponse
  {
    var all = headers
    all["Content-Type"] = "application/problem+json"
    let text =
      #"{"type":"https://docs.oathid.dev/errors/\#(code)","title":"T","status":\#(status),"code":"\#(code)","trace_id":"srv-trace"\#(extra)}"#
    return MockResponse(status: status, headers: all, body: Data(text.utf8))
  }

  static func empty(_ status: Int) -> MockResponse {
    MockResponse(status: status)
  }
}

struct NetworkDown: Error {}

/// A transport that answers with handlers for each method and path, and records the
/// requests.
final class MockTransport: HTTPTransport, @unchecked Sendable {
  typealias Handler = @Sendable (URLRequest) async throws -> MockResponse
  private let lock = NSLock()
  private var handlers: [String: [Handler]] = [:]
  private var fallback: [String: Handler] = [:]
  private(set) var requestsStore: [URLRequest] = []

  var requests: [URLRequest] {
    lock.withLock { requestsStore }
  }

  /// Answers one request with the method and the path, in the sequence of the calls.
  func once(_ method: String, _ path: String, _ handler: @escaping Handler) {
    lock.withLock { handlers["\(method) \(path)", default: []].append(handler) }
  }

  func once(_ method: String, _ path: String, _ response: MockResponse) {
    once(method, path) { _ in response }
  }

  /// Answers each request with the method and the path that has no `once` handler.
  func always(_ method: String, _ path: String, _ handler: @escaping Handler) {
    lock.withLock { fallback["\(method) \(path)"] = handler }
  }

  func always(_ method: String, _ path: String, _ response: MockResponse) {
    always(method, path) { _ in response }
  }

  func requests(_ method: String, _ path: String) -> [URLRequest] {
    requests.filter { $0.httpMethod == method && $0.url?.path == path }
  }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let key = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "")"
    let handler: Handler? = lock.withLock {
      requestsStore.append(request)
      if var list = handlers[key], !list.isEmpty {
        let first = list.removeFirst()
        handlers[key] = list
        return first
      }
      return fallback[key]
    }
    guard let handler else {
      throw URLError(.unsupportedURL)
    }
    let response = try await handler(request)
    guard let url = request.url,
      let http = HTTPURLResponse(
        url: url, statusCode: response.status, httpVersion: "HTTP/1.1", headerFields: response.headers)
    else { throw URLError(.badServerResponse) }
    return (response.body, http)
  }
}

/// A store in the memory, with a record of the operations.
final class MemoryStore: SecureStore, @unchecked Sendable {
  private let lock = NSLock()
  private var values: [String: Data] = [:]
  private(set) var operationsStore: [String] = []
  var failWrites = false

  var operations: [String] { lock.withLock { operationsStore } }
  var keys: [String] { lock.withLock { Array(values.keys) } }

  func read(_ key: String) throws -> Data? {
    lock.withLock { values[key] }
  }

  func write(_ value: Data, for key: String) throws {
    try lock.withLock {
      if failWrites { throw URLError(.cannotWriteToFile) }
      values[key] = value
      operationsStore.append("write \(key)")
    }
  }

  func delete(_ key: String) throws {
    lock.withLock {
      values[key] = nil
      operationsStore.append("delete \(key)")
    }
  }

  func record(_ text: String) {
    lock.withLock { operationsStore.append(text) }
  }

  /// All values as text, for the search of secrets.
  var allText: String {
    lock.withLock { values.values.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "\n") }
  }
}

/// A log sink that keeps all events.
final class CapturingLogSink: LogSink, @unchecked Sendable {
  private let lock = NSLock()
  private var eventsStore: [LogEvent] = []
  var events: [LogEvent] { lock.withLock { eventsStore } }

  func log(_ event: LogEvent) {
    lock.withLock { eventsStore.append(event) }
  }
}

extension URLRequest {
  /// The JSON body as an object.
  var jsonBody: [String: Any] {
    guard let body = httpBody, let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
    else {
      return [:]
    }
    return object
  }

  /// The form body as a dictionary.
  var formBody: [String: String] {
    guard let body = httpBody, let text = String(data: body, encoding: .utf8) else { return [:] }
    var result: [String: String] = [:]
    for pair in text.split(separator: "&") {
      let parts = pair.split(separator: "=", maxSplits: 1).map {
        String($0).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String($0)
      }
      if parts.count == 2 { result[parts[0]] = parts[1] }
    }
    return result
  }
}
