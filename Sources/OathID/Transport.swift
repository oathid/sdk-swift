import Foundation

/// The HTTP layer of the SDK. The default is ``URLSessionTransport``. A test can give
/// its own transport.
public protocol HTTPTransport: Sendable {
  /// Sends the request and returns the body and the response. Throws for a request
  /// without a response, for example a `URLError`.
  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// The default transport: a `URLSession` without cookies and without a cache.
///
/// Native mode uses no cookies (API design, section 3), and the responses hold tokens.
/// Thus the session stores no cookie and no response.
public struct URLSessionTransport: HTTPTransport {
  private let session: URLSession

  /// A transport with an ephemeral configuration that stores no cookies and no
  /// responses.
  public init() {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpCookieAcceptPolicy = .never
    configuration.httpShouldSetCookies = false
    configuration.httpCookieStorage = nil
    configuration.urlCache = nil
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    configuration.timeoutIntervalForRequest = 30
    self.session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
  }

  /// A transport with a session that you configure.
  public init(session: URLSession) {
    self.session = session
  }

  public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else {
      throw URLError(.badServerResponse)
    }
    return (data, http)
  }
}

/// Refuses HTTP redirects. The Flow API and the OAuth endpoints do not redirect a
/// request of the SDK, and a redirect could send the flow token or the access token to a
/// different host. The SDK gets the 3xx response.
final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest
  ) async -> URLRequest? {
    nil
  }
}

/// A response of the server.
struct APIResponse: Sendable {
  let status: Int
  let data: Data
  let headers: [String: String]
  let traceID: String

  func header(_ name: String) -> String? {
    headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
  }

  var isProblem: Bool {
    header("Content-Type")?.lowercased().hasPrefix("application/problem+json") == true
  }

  func error() -> any OathIDError {
    ErrorMapping.error(status: status, body: data, headers: headers, fallbackTraceID: traceID)
  }

  /// The typed error of a response of the token endpoint.
  func tokenError() -> any OathIDError {
    ErrorMapping.tokenError(status: status, body: data, headers: headers, fallbackTraceID: traceID)
  }
}

/// The requests to the server: the URLs, the common headers, the logs and the errors
/// for a request without a response.
struct APIClient: Sendable {
  let issuer: URL
  let transport: any HTTPTransport
  let log: any LogSink
  let acceptLanguage: String?

  /// The URL of a path relative to the issuer URL. The issuer URL can have a path, for
  /// example `/t/{slug}`.
  func url(_ path: String, query: [URLQueryItem] = []) -> URL {
    var base = issuer.absoluteString
    while base.hasSuffix("/") { base.removeLast() }
    var components = URLComponents(string: base + path) ?? URLComponents()
    if !query.isEmpty { components.queryItems = query }
    return components.url ?? issuer
  }

  /// Sends a request with the headers `traceparent`, `Accept` and `Accept-Language`.
  func send(
    method: String, url: URL, headers: [String: String] = [:], body: Data? = nil,
    contentType: String? = nil, traceID: String = Trace.newTraceID()
  ) async throws -> APIResponse {
    var request = URLRequest(url: url)
    request.httpMethod = method
    request.httpBody = body
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue(Trace.traceparent(traceID: traceID), forHTTPHeaderField: "traceparent")
    if let acceptLanguage {
      request.setValue(acceptLanguage, forHTTPHeaderField: "Accept-Language")
    }
    if let contentType {
      request.setValue(contentType, forHTTPHeaderField: "Content-Type")
    }
    for (name, value) in headers {
      request.setValue(value, forHTTPHeaderField: name)
    }
    let start = Date()
    let data: Data
    let response: HTTPURLResponse
    do {
      (data, response) = try await transport.send(request)
    } catch {
      let code = (error as? URLError)?.code
      log.error(
        "http.failed", .method(method), .path(url.path), .errorCode("network_error"), .traceID(traceID))
      throw NetworkError(traceID: traceID, urlErrorCode: code)
    }
    var headerMap: [String: String] = [:]
    for (key, value) in response.allHeaderFields {
      if let key = key as? String, let value = value as? String {
        headerMap[key] = value
      }
    }
    log.debug(
      "http.response", .method(method), .path(url.path), .status(response.statusCode),
      .milliseconds(Int(Date().timeIntervalSince(start) * 1000)), .traceID(traceID))
    return APIResponse(status: response.statusCode, data: data, headers: headerMap, traceID: traceID)
  }

  /// Sends a JSON body.
  func sendJSON(
    method: String, url: URL, json: some Encodable, headers: [String: String] = [:],
    traceID: String = Trace.newTraceID()
  ) async throws -> APIResponse {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let body = try encoder.encode(json)
    return try await send(
      method: method, url: url, headers: headers, body: body, contentType: "application/json",
      traceID: traceID)
  }

  /// Sends a form body (`application/x-www-form-urlencoded`), for the OAuth endpoints.
  func sendForm(
    url: URL, form: [(String, String)], traceID: String = Trace.newTraceID()
  ) async throws -> APIResponse {
    let body = form.map { "\(FormEncoding.escape($0.0))=\(FormEncoding.escape($0.1))" }
      .joined(separator: "&")
    return try await send(
      method: "POST", url: url, body: Data(body.utf8),
      contentType: "application/x-www-form-urlencoded", traceID: traceID)
  }

  /// Decodes a JSON body, or throws ``ClientError/Code/invalidResponse``.
  func decode<T: Decodable>(_ type: T.Type, from response: APIResponse) throws -> T {
    do {
      return try JSONDecoder().decode(type, from: response.data)
    } catch {
      log.error("http.decode_failed", .status(response.status), .traceID(response.traceID))
      throw ClientError(.invalidResponse, traceID: response.traceID)
    }
  }
}

/// The form encoding of the OAuth endpoints (HTML, `application/x-www-form-urlencoded`).
enum FormEncoding {
  // ASCII only: CharacterSet.alphanumerics also has the letters of other scripts.
  private static let allowed = CharacterSet(
    charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._*")

  static func escape(_ value: String) -> String {
    let encoded = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    return encoded.replacingOccurrences(of: "%20", with: "+")
  }
}
