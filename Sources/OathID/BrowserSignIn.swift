import AuthenticationServices
import Foundation

/// The callback of a browser sign-in: the redirect URI of the client.
public enum BrowserCallback: Sendable, Hashable {
  /// A private-use scheme, for example `com.example.app:/callback` (RFC 8252, section 7.1).
  case customScheme(String)
  /// A claimed `https` URI (RFC 8252, section 7.2). iOS 17.4 or a more recent version.
  case https(host: String, path: String)
}

/// The system browser for a sign-in (RFC 8252). The default is
/// ``SystemWebAuthenticationSession``. A test can give its own session.
public protocol WebAuthenticationSession: Sendable {
  /// Opens the URL in the system browser, and returns the URL of the callback.
  ///
  /// - Parameter ephemeral: True for a browser session without the cookies of Safari.
  func authenticate(url: URL, callback: BrowserCallback, ephemeral: Bool) async throws -> URL
}

/// The options of ``OathIDClient/signInWithBrowser(options:session:)``.
public struct BrowserSignInOptions: Sendable, Hashable {
  /// The requested `acr` values, in the sequence of preference.
  public var acrValues: [String]
  /// The maximum age of the last authentication, in seconds.
  public var maxAge: Int?
  /// The OIDC `prompt`, for example `login`.
  public var prompt: String?
  /// The identifier to show in the sign-in screen (`login_hint`).
  public var loginHint: String?
  /// The scopes. `nil` gives the scopes of the configuration.
  public var scopes: [String]?
  /// True for a browser session without the cookies of Safari. Then iOS shows no
  /// prompt before the sign-in, but the person must sign in again each time.
  public var ephemeral: Bool

  public init(
    acrValues: [String] = [], maxAge: Int? = nil, prompt: String? = nil, loginHint: String? = nil,
    scopes: [String]? = nil, ephemeral: Bool = false
  ) {
    self.acrValues = acrValues
    self.maxAge = maxAge
    self.prompt = prompt
    self.loginHint = loginHint
    self.scopes = scopes
    self.ephemeral = ephemeral
  }
}

/// `ASWebAuthenticationSession` of AuthenticationServices.
public struct SystemWebAuthenticationSession: WebAuthenticationSession {
  private let anchor: @MainActor @Sendable () -> ASPresentationAnchor

  /// - Parameter anchor: The window that shows the browser sheet.
  public init(anchor: @escaping @MainActor @Sendable () -> ASPresentationAnchor) {
    self.anchor = anchor
  }

  public func authenticate(url: URL, callback: BrowserCallback, ephemeral: Bool) async throws -> URL {
    let anchor = self.anchor
    return try await withCheckedThrowingContinuation { continuation in
      Task { @MainActor in
        BrowserRun.start(
          url: url, callback: callback, ephemeral: ephemeral, anchor: anchor, continuation: continuation)
      }
    }
  }
}

/// One `ASWebAuthenticationSession`. It keeps itself until the completion.
@MainActor
private final class BrowserRun: NSObject, ASWebAuthenticationPresentationContextProviding {
  private let anchor: @MainActor @Sendable () -> ASPresentationAnchor
  private var session: ASWebAuthenticationSession?
  private var keepAlive: BrowserRun?

  private init(anchor: @escaping @MainActor @Sendable () -> ASPresentationAnchor) {
    self.anchor = anchor
  }

  static func start(
    url: URL, callback: BrowserCallback, ephemeral: Bool,
    anchor: @escaping @MainActor @Sendable () -> ASPresentationAnchor,
    continuation: CheckedContinuation<URL, any Error>
  ) {
    let run = BrowserRun(anchor: anchor)
    let completion: @Sendable (URL?, (any Error)?) -> Void = { url, error in
      let code = (error as? ASWebAuthenticationSessionError)?.code
      Task { @MainActor in
        run.keepAlive = nil
        run.session = nil
        if let url {
          continuation.resume(returning: url)
        } else if code == .canceledLogin {
          continuation.resume(throwing: ClientError(.browserCancelled))
        } else {
          continuation.resume(throwing: ClientError(.browserFailed))
        }
      }
    }
    let session: ASWebAuthenticationSession
    switch callback {
    case .customScheme(let scheme):
      session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme, completionHandler: completion)
    case .https(let host, let path):
      if #available(iOS 17.4, macOS 14.4, *) {
        session = ASWebAuthenticationSession(
          url: url, callback: .https(host: host, path: path), completionHandler: completion)
      } else {
        continuation.resume(throwing: ClientError(.invalidConfiguration))
        return
      }
    }
    session.prefersEphemeralWebBrowserSession = ephemeral
    session.presentationContextProvider = run
    run.session = session
    run.keepAlive = run
    if !session.start() {
      run.keepAlive = nil
      run.session = nil
      continuation.resume(throwing: ClientError(.browserFailed))
    }
  }

  nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    MainActor.assumeIsolated { anchor() }
  }
}

extension OathIDClient {
  /// Signs in through the authorize endpoint in the system browser (RFC 8252), with PKCE,
  /// `state` and `nonce`. The tokens go to the same store and the same refresh as the
  /// tokens of a flow.
  ///
  /// Use it for a client without the first-party flag, and for the social sign-in. The
  /// configuration must have the redirect URI of the client: a private-use scheme, or a
  /// claimed `https` URI from iOS 17.4.
  ///
  /// - Throws: ``ClientError`` with ``ClientError/Code/browserCancelled`` if the person
  ///   closed the browser, ``ClientError/Code/stateMismatch`` for a callback with an
  ///   incorrect `state`, and ``ProblemError`` with the OAuth error of the callback, for
  ///   example `access_denied`.
  @discardableResult
  public func signInWithBrowser(
    options: BrowserSignInOptions = BrowserSignInOptions(), session browser: any WebAuthenticationSession
  )
    async throws -> Credentials
  {
    guard let redirectText = configuration.redirectURI, let redirect = URLComponents(string: redirectText),
      let scheme = redirect.scheme?.lowercased()
    else {
      throw ClientError(.invalidConfiguration)
    }
    let callback: BrowserCallback
    if scheme == "https" {
      guard let host = redirect.host else { throw ClientError(.invalidConfiguration) }
      callback = .https(host: host, path: redirect.path.isEmpty ? "/" : redirect.path)
    } else {
      callback = .customScheme(scheme)
    }
    let document = try await discovery.get()
    let pkce = try PKCE.make()
    let state = try Random.token(16)
    let nonce = try Random.token(16)
    let traceID = Trace.newTraceID()
    guard var components = URLComponents(string: document.authorizationEndpoint) else {
      throw ClientError(.invalidResponse)
    }
    var query = components.queryItems ?? []
    query += [
      URLQueryItem(name: "response_type", value: "code"),
      URLQueryItem(name: "client_id", value: configuration.clientID),
      URLQueryItem(name: "redirect_uri", value: redirectText),
      URLQueryItem(name: "scope", value: (options.scopes ?? configuration.scopes).joined(separator: " ")),
      URLQueryItem(name: "state", value: state),
      URLQueryItem(name: "nonce", value: nonce),
      URLQueryItem(name: "code_challenge", value: pkce.challenge),
      URLQueryItem(name: "code_challenge_method", value: pkce.method),
    ]
    if let locale = configuration.locale ?? DeviceLocale.preferred() {
      query.append(URLQueryItem(name: "ui_locales", value: locale))
    }
    if !options.acrValues.isEmpty {
      query.append(URLQueryItem(name: "acr_values", value: options.acrValues.joined(separator: " ")))
    }
    if let maxAge = options.maxAge { query.append(URLQueryItem(name: "max_age", value: String(maxAge))) }
    if let prompt = options.prompt { query.append(URLQueryItem(name: "prompt", value: prompt)) }
    if let loginHint = options.loginHint { query.append(URLQueryItem(name: "login_hint", value: loginHint)) }
    components.queryItems = query
    // A "+" in a value is a space in a form query: escape it.
    components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(
      of: "+", with: "%2B")
    guard let url = components.url else { throw ClientError(.invalidResponse) }

    log.info("browser.started", .traceID(traceID))
    let result = try await browser.authenticate(url: url, callback: callback, ephemeral: options.ephemeral)
    let response = BrowserResponse(url: result)
    guard response.state == state else {
      log.error("browser.state_mismatch", .traceID(traceID))
      throw ClientError(.stateMismatch, traceID: traceID)
    }
    if let issuer = response.issuer, issuer != configuration.issuerString {
      throw ClientError(.issuerMismatch, traceID: traceID)
    }
    if let error = response.error {
      log.info("browser.error", .errorCode(error), .traceID(traceID))
      throw ProblemError(
        status: 400, problem: Problem(status: 400, code: error, traceID: nil), fallbackTraceID: traceID)
    }
    guard let code = response.code else { throw ClientError(.invalidResponse, traceID: traceID) }
    let credentials = try await session.exchange(
      code: code, codeVerifier: pkce.verifier, nonce: nonce, redirectURI: redirectText, traceID: traceID)
    log.info("browser.completed", .traceID(traceID))
    return credentials
  }
}

/// The values of the callback URL of the authorize endpoint.
struct BrowserResponse {
  let code: String?
  let state: String?
  let error: String?
  let issuer: String?

  init(url: URL) {
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
    code = value("code")
    state = value("state")
    error = value("error")
    issuer = value("iss").map { text in
      var issuer = text
      while issuer.hasSuffix("/") { issuer.removeLast() }
      return issuer
    }
  }
}
