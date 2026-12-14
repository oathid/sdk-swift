import Foundation

/// The result of ``Session/signOut()``.
public enum SignOutOutcome: Sendable, Equatable {
  /// The server ended the session and revoked the refresh token.
  case complete
  /// The SDK removed the tokens from the store, but the server did not confirm the end
  /// of the session, for example because the network is down. The code is the code of
  /// the error.
  case localOnly(code: String)
}

/// The session of the app: the tokens in the secure store, the refresh and the session
/// endpoints of the Flow API.
///
/// The refresh runs one at a time. The SDK writes the new refresh token to the store
/// before it gives the new access token to the app. The server revokes the session when
/// a used refresh token comes back, thus two parallel refreshes would sign the person
/// out.
public actor Session {
  private let configuration: OathIDConfiguration
  private let api: APIClient
  private let discovery: Discovery
  private let store: any SecureStore
  private let log: any LogSink
  private let now: @Sendable () -> Date
  private var tokens: TokenSet?
  private var loaded = false
  private var refreshTask: Task<TokenSet, any Error>?
  /// Increases at each removal of the tokens. A refresh that started before a removal
  /// does not write its tokens.
  private var generation = 0

  init(
    configuration: OathIDConfiguration, api: APIClient, discovery: Discovery, store: any SecureStore,
    log: any LogSink, now: @escaping @Sendable () -> Date = { Date() }
  ) {
    self.configuration = configuration
    self.api = api
    self.discovery = discovery
    self.store = store
    self.log = log
    self.now = now
  }

  // MARK: State

  /// True if the store has tokens of a session. False also when the store cannot read
  /// its values, for example before the first unlock of the device. Use
  /// ``credentials()`` to get the error of the store.
  public var isSignedIn: Bool {
    (try? loadTokens()) != nil
  }

  /// The access token and the claims of the ID token, without a refresh. `nil` if the
  /// app is not signed in.
  public func credentials() throws -> Credentials? {
    try loadTokens()?.credentials
  }

  /// A valid access token. The SDK refreshes the token if it expires in less than the
  /// refresh margin of the configuration.
  ///
  /// - Throws: ``SessionEndedError`` if the app is not signed in or the refresh failed
  ///   with `invalid_grant`. ``NetworkError`` if the refresh did not get a response.
  public func accessToken() async throws -> String {
    guard let current = try loadTokens() else {
      throw SessionEndedError(code: "no_session", traceID: nil)
    }
    if current.expiresAt.timeIntervalSince(now()) > configuration.refreshMargin {
      return current.accessToken
    }
    return try await refreshTokens().accessToken
  }

  /// Refreshes the tokens now, and returns the new access token. A call during a refresh
  /// gets the result of that refresh: the SDK sends one refresh request.
  @discardableResult
  public func refresh() async throws -> String {
    try await refreshTokens().accessToken
  }

  // MARK: Session endpoints

  /// The current session and its identity (`GET /v1/session`).
  public func info() async throws -> SessionInfo {
    let response = try await authorized(method: "GET", path: "/v1/session")
    guard response.status == 200 else { throw response.error() }
    return try api.decode(SessionInfo.self, from: response)
  }

  /// A page of the active sessions of the identity (`GET /v1/sessions`), the newest
  /// first.
  public func sessions(cursor: String? = nil, limit: Int? = nil) async throws -> Page<SessionSummary> {
    var query: [URLQueryItem] = []
    if let cursor { query.append(URLQueryItem(name: "cursor", value: cursor)) }
    if let limit { query.append(URLQueryItem(name: "limit", value: String(limit))) }
    let response = try await authorized(method: "GET", path: "/v1/sessions", query: query)
    guard response.status == 200 else { throw response.error() }
    return try api.decode(Page<SessionSummary>.self, from: response)
  }

  /// Revokes a session of the identity (`DELETE /v1/sessions/{session_id}`). If it is
  /// the session of this app, the SDK also removes the tokens from the store.
  public func revokeSession(_ sessionID: String) async throws {
    let current = try loadTokens()?.claims?.sessionID
    let response = try await authorized(method: "DELETE", path: "/v1/sessions/\(pathEscape(sessionID))")
    guard response.status == 204 || response.status == 200 else { throw response.error() }
    log.info("session.revoked", .status(response.status))
    if current == sessionID {
      try clear()
    }
  }

  /// All data of the identity as JSON (`GET /v1/session/export`).
  ///
  /// - Throws: ``ReauthenticationRequiredError`` if the last authentication is too old.
  ///   Do a step-up with its `maxAge`, then call this function again.
  public func exportData() async throws -> Data {
    let response = try await authorized(method: "GET", path: "/v1/session/export")
    guard response.status == 200 else { throw response.error() }
    return response.data
  }

  /// Signs out: ends the session on the server (`DELETE /v1/session`), revokes the
  /// refresh token (RFC 7009) and removes the tokens from the store. The store has no
  /// token of the session after this call, also when the server is not available.
  @discardableResult
  public func signOut() async -> SignOutOutcome {
    guard let current = try? loadTokens() else {
      try? clear()
      return .complete
    }
    var failure: String?
    do {
      let response = try await api.send(
        method: "DELETE", url: api.url("/v1/session"),
        headers: ["Authorization": "Bearer \(current.accessToken)"])
      if response.status != 204 && response.status != 200 && response.status != 401 {
        failure = response.error().code
      }
    } catch let error as any OathIDError {
      failure = error.code
    } catch {
      failure = "sign_out_failed"
    }
    if let refreshToken = current.refreshToken {
      do {
        try await revoke(refreshToken)
      } catch let error as any OathIDError {
        failure = failure ?? error.code
      } catch {
        failure = failure ?? "sign_out_failed"
      }
    }
    do {
      try clear()
    } catch {
      failure = failure ?? "store_failed"
    }
    if let failure {
      log.error("session.signed_out_locally", .errorCode(failure))
      return .localOnly(code: failure)
    }
    log.info("session.signed_out")
    return .complete
  }

  /// Sends a request to an API of the enterprise with the access token. After `401`, the
  /// SDK refreshes the token and sends the request one more time.
  ///
  /// - Throws: ``StepUpRequiredError`` for the challenge `insufficient_user_authentication`
  ///   of RFC 9470. ``SessionEndedError`` if the refresh failed.
  public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let token = try await accessToken()
    var (data, response) = try await sendWithToken(request, token: token)
    if response.statusCode == 401, !isStepUpChallenge(response) {
      let fresh = try await tokenAfterUnauthorized(used: token)
      (data, response) = try await sendWithToken(request, token: fresh)
      if response.statusCode == 401, !isStepUpChallenge(response) {
        try? clear()
        throw SessionEndedError(code: "unauthenticated", status: 401)
      }
    }
    if let challenge = StepUpChallenge.parse(response) {
      throw StepUpRequiredError(
        acrValues: challenge.acrValues, maxAge: challenge.maxAge, status: response.statusCode)
    }
    return (data, response)
  }

  // MARK: Internal (OathIDClient)

  /// Gets the tokens for an authorization code of a native flow or of the browser
  /// sign-in, and writes them to the store.
  func exchange(code: String, codeVerifier: String, nonce: String, redirectURI: String?, traceID: String)
    async throws -> Credentials
  {
    let document = try await discovery.get()
    guard let endpoint = URL(string: document.tokenEndpoint) else {
      throw ClientError(.invalidResponse, traceID: traceID)
    }
    var form: [(String, String)] = [
      ("grant_type", "authorization_code"),
      ("code", code),
      ("client_id", configuration.clientID),
      ("code_verifier", codeVerifier),
    ]
    if let redirectURI {
      form.append(("redirect_uri", redirectURI))
    }
    let response = try await api.sendForm(url: endpoint, form: form, traceID: traceID)
    guard response.status == 200 else {
      let error = response.tokenError()
      log.error("session.code_exchange_failed", .status(response.status), .errorCode(error.code))
      throw error
    }
    let body = try api.decode(TokenResponse.self, from: response)
    let next = try tokenSet(from: body, nonce: nonce, previous: nil, traceID: response.traceID)
    try save(next)
    log.info("session.signed_in", .traceID(response.traceID))
    return next.credentials
  }

  /// The access token for a request after `401`: the token of a refresh that occurred
  /// after the first request, else a new refresh.
  func tokenAfterUnauthorized(used: String) async throws -> String {
    if let current = try loadTokens(), current.accessToken != used {
      return current.accessToken
    }
    return try await refreshTokens().accessToken
  }

  /// Removes the tokens from the memory and from the store.
  func clear() throws {
    tokens = nil
    loaded = true
    generation += 1
    do {
      try store.delete(configuration.storeKey("tokens"))
    } catch {
      throw ClientError(.storeFailed)
    }
  }

  // MARK: Private

  private func authorized(method: String, path: String, query: [URLQueryItem] = []) async throws
    -> APIResponse
  {
    let url = api.url(path, query: query)
    let token = try await accessToken()
    var response = try await api.send(method: method, url: url, headers: ["Authorization": "Bearer \(token)"])
    if response.status == 401 {
      let fresh = try await tokenAfterUnauthorized(used: token)
      response = try await api.send(method: method, url: url, headers: ["Authorization": "Bearer \(fresh)"])
      if response.status == 401 {
        try? clear()
        // The code and the trace ID of the problem, else of the request.
        let problem = response.error()
        log.error("session.ended", .errorCode(problem.code), .traceID(response.traceID))
        throw SessionEndedError(code: problem.code, traceID: problem.traceID, status: 401)
      }
    }
    return response
  }

  private func refreshTokens() async throws -> TokenSet {
    if let refreshTask {
      return try await refreshTask.value
    }
    let task = Task { try await self.performRefresh() }
    refreshTask = task
    defer { refreshTask = nil }
    return try await task.value
  }

  private func performRefresh() async throws -> TokenSet {
    let startGeneration = generation
    guard let current = try loadTokens() else {
      throw SessionEndedError(code: "no_session", traceID: nil)
    }
    guard let refreshToken = current.refreshToken else {
      try clear()
      log.info("session.ended", .errorCode("no_refresh_token"))
      throw SessionEndedError(code: "no_refresh_token", traceID: nil)
    }
    let document = try await discovery.get()
    guard let endpoint = URL(string: document.tokenEndpoint) else {
      throw ClientError(.invalidResponse)
    }
    let response = try await api.sendForm(
      url: endpoint,
      form: [
        ("grant_type", "refresh_token"),
        ("refresh_token", refreshToken),
        ("client_id", configuration.clientID),
      ])
    guard response.status == 200 else {
      let error = response.tokenError()
      if error is SessionEndedError {
        try clear()
        log.info("session.ended", .errorCode("invalid_grant"), .traceID(response.traceID))
        throw SessionEndedError(code: "invalid_grant", traceID: response.traceID, status: response.status)
      }
      log.error("session.refresh_failed", .status(response.status), .errorCode(error.code))
      throw error
    }
    let body = try api.decode(TokenResponse.self, from: response)
    let next = try tokenSet(from: body, nonce: nil, previous: current, traceID: response.traceID)
    guard generation == startGeneration else {
      // A sign-out removed the tokens during the request.
      throw SessionEndedError(code: "signed_out", traceID: response.traceID)
    }
    // The store first: if the write fails, the app does not get the new access token.
    try save(next)
    log.info("session.refreshed", .traceID(response.traceID))
    return next
  }

  private func tokenSet(from body: TokenResponse, nonce: String?, previous: TokenSet?, traceID: String) throws
    -> TokenSet
  {
    var claims = previous?.claims
    if let idToken = body.idToken {
      claims = try IDTokenValidator.validate(
        idToken, issuer: configuration.issuerString, clientID: configuration.clientID, nonce: nonce,
        clockSkew: configuration.clockSkew, now: now())
      if nonce == nil, let previousNonce = previous?.claims?.nonce, let newNonce = claims?.nonce,
        newNonce != previousNonce
      {
        throw ClientError(.nonceMismatch, traceID: traceID)
      }
      if let previous = previous?.claims, previous.subject != claims?.subject {
        throw ClientError(.invalidIDToken, traceID: traceID)
      }
    } else if previous == nil, configuration.scopes.contains("openid") {
      throw ClientError(.invalidIDToken, traceID: traceID)
    }
    return TokenSet(
      accessToken: body.accessToken,
      refreshToken: body.refreshToken ?? previous?.refreshToken,
      idToken: body.idToken ?? previous?.idToken,
      tokenType: body.tokenType ?? "Bearer",
      scope: body.scope ?? previous?.scope,
      expiresAt: now().addingTimeInterval(body.expiresIn ?? 300),
      claims: claims)
  }

  private func revoke(_ refreshToken: String) async throws {
    let document = try await discovery.get()
    guard let endpointText = document.revocationEndpoint, let endpoint = URL(string: endpointText) else {
      return
    }
    let response = try await api.sendForm(
      url: endpoint,
      form: [
        ("token", refreshToken),
        ("token_type_hint", "refresh_token"),
        ("client_id", configuration.clientID),
      ])
    guard response.status == 200 else { throw response.error() }
  }

  private func loadTokens() throws -> TokenSet? {
    if loaded { return tokens }
    let data: Data?
    do {
      data = try store.read(configuration.storeKey("tokens"))
    } catch {
      throw ClientError(.storeFailed)
    }
    if let data {
      tokens = try? JSONDecoder().decode(TokenSet.self, from: data)
      if tokens == nil {
        try? store.delete(configuration.storeKey("tokens"))
      }
    }
    loaded = true
    return tokens
  }

  private func save(_ next: TokenSet) throws {
    do {
      try store.write(try JSONEncoder().encode(next), for: configuration.storeKey("tokens"))
    } catch {
      log.error("session.store_failed", .errorCode("store_failed"))
      throw ClientError(.storeFailed)
    }
    tokens = next
    loaded = true
  }

  private func sendWithToken(_ request: URLRequest, token: String) async throws -> (Data, HTTPURLResponse) {
    var request = request
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    if request.value(forHTTPHeaderField: "traceparent") == nil {
      request.setValue(Trace.traceparent(traceID: Trace.newTraceID()), forHTTPHeaderField: "traceparent")
    }
    do {
      return try await api.transport.send(request)
    } catch {
      throw NetworkError(traceID: nil, urlErrorCode: (error as? URLError)?.code)
    }
  }

  private func isStepUpChallenge(_ response: HTTPURLResponse) -> Bool {
    StepUpChallenge.parse(response) != nil
  }
}
