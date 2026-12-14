import Foundation

/// The entry point of the SDK: the flows of native mode and the session.
///
/// ```swift
/// let oathid = OathIDClient(configuration: OathIDConfiguration(
///   issuer: URL(string: "https://login.example.com")!,
///   clientID: "cli_app"))
///
/// var flow = try await oathid.start(.signIn)
/// flow = try await oathid.submit(flow, values: ["identifier": "ada@example.com", "method": "email_code"])
/// flow = try await oathid.submit(flow, values: ["code": "123456"])
/// // The flow has the result `authorization_code`: the session has the tokens.
/// let token = try await oathid.session.accessToken()
/// ```
public final class OathIDClient: Sendable {
  public let configuration: OathIDConfiguration
  /// The session: the tokens, the refresh and the session endpoints.
  public let session: Session
  let flows: FlowEngine
  let api: APIClient
  let discovery: Discovery
  let log: any LogSink

  /// A client with the Keychain as the store.
  ///
  /// - Parameters:
  ///   - configuration: The issuer, the client and the scopes.
  ///   - store: The store of the flow state and of the tokens.
  ///   - transport: The HTTP layer.
  ///   - logSink: The receiver of the log events. The events contain no personal data,
  ///     no codes and no tokens.
  public convenience init(
    configuration: OathIDConfiguration, store: any SecureStore = KeychainStore(),
    transport: any HTTPTransport = URLSessionTransport(), logSink: any LogSink = OSLogSink()
  ) {
    self.init(
      configuration: configuration, store: store, transport: transport, logSink: logSink,
      makeSecrets: FlowSecrets.random, deviceLocale: { DeviceLocale.preferred() })
  }

  /// The initializer with the sources of the random values and of the device locale. The
  /// contract tests give fixed values.
  init(
    configuration: OathIDConfiguration, store: any SecureStore, transport: any HTTPTransport,
    logSink: any LogSink, makeSecrets: @escaping @Sendable () throws -> FlowSecrets,
    deviceLocale: @escaping @Sendable () -> String?
  ) {
    self.configuration = configuration
    self.log = logSink
    self.api = APIClient(
      issuer: configuration.issuer, transport: transport, log: logSink,
      acceptLanguage: DeviceLocale.acceptLanguage())
    self.discovery = Discovery(api: api, issuer: configuration.issuerString)
    self.session = Session(
      configuration: configuration, api: api, discovery: discovery, store: store, log: logSink)
    self.flows = FlowEngine(
      configuration: configuration, api: api, store: store, log: logSink, makeSecrets: makeSecrets,
      deviceLocale: deviceLocale)
  }

  /// Starts a flow in native mode.
  ///
  /// The `settings` and `step_up` flows need a session: the SDK sends its access token.
  /// For the other flow types, the SDK sends no token.
  public func start(_ type: FlowType, options: FlowStartOptions = FlowStartOptions()) async throws -> Flow {
    try await withSession(type) { token in
      try await self.flows.start(type, options: options, accessToken: token)
    }
  }

  /// Starts a `step_up` flow for a challenge of RFC 9470 or for a
  /// ``ReauthenticationRequiredError``. After the flow, the session has new tokens with
  /// the requested level.
  public func stepUp(acrValues: [String] = [], maxAge: Int? = nil) async throws -> Flow {
    try await start(.stepUp, options: FlowStartOptions(acrValues: acrValues, maxAge: maxAge))
  }

  /// Starts a `step_up` flow for the challenge of a ``StepUpRequiredError``.
  public func stepUp(for error: StepUpRequiredError) async throws -> Flow {
    try await stepUp(acrValues: error.acrValues, maxAge: error.maxAge)
  }

  /// The active flow of the type, read again from the server, or `nil` if the SDK has no
  /// active flow of that type. Call it after a restart of the app, for example while the
  /// person reads an email code.
  public func resume(_ type: FlowType) async throws -> Flow? {
    guard try await flows.hasFlow(type) else { return nil }
    let resumed: Flow?
    do {
      resumed = try await withSession(type) { token in
        try await self.flows.resume(type, accessToken: token)
      }
    } catch let error as SessionEndedError {
      // The flow belongs to a session that ended: it cannot continue.
      await flows.clearAll(types: [type])
      throw error
    }
    guard let resumed else { return nil }
    return try await completeIfCode(resumed)
  }

  /// Reads the current state of the flow again, for example after
  /// ``StepMismatchError``.
  public func reload(_ flow: Flow) async throws -> Flow {
    let next = try await withSession(flow.type) { token in
      try await self.flows.reload(flow, accessToken: token)
    }
    return try await completeIfCode(next)
  }

  /// Sends the values of the current step.
  ///
  /// If the values are not correct, the server returns the flow with messages in the
  /// nodes: this function returns that flow and does not throw. Use ``Flow/hasErrors``
  /// and ``Flow/messages(ofType:)``.
  ///
  /// When the flow gives the result `authorization_code`, the SDK gets the tokens with
  /// the PKCE verifier and writes them to the store before it returns.
  public func submit(_ flow: Flow, values: SubmitValues) async throws -> Flow {
    let next = try await withSession(flow.type) { token in
      try await self.flows.submit(flow, values: values, accessToken: token)
    }
    return try await completeIfCode(next)
  }

  /// Sends the button: its name with its value, together with the other values.
  public func submit(_ flow: Flow, button: ButtonNode, values: SubmitValues = [:]) async throws -> Flow {
    var all = values
    all[button.name] = .string(button.value)
    return try await submit(flow, values: all)
  }

  /// Does the ceremony of a `passkey` node with the authenticator, and sends its result
  /// as the value of the node, together with the other values.
  ///
  /// - Throws: ``PasskeyError`` if the ceremony did not complete, for example
  ///   ``PasskeyError/Code/cancelled`` when the person cancelled the system sheet.
  public func submitPasskey(
    _ flow: Flow, node: PasskeyNode, authenticator: any PasskeyAuthenticator, values: SubmitValues = [:]
  ) async throws -> Flow {
    let credential: JSONValue
    do {
      switch node.ceremony {
      case .create:
        credential = try await authenticator.create(try PasskeyCreationRequest(node: node))
      case .get:
        credential = try await authenticator.get(try PasskeyAssertionRequest(node: node))
      default:
        throw PasskeyError(.unsupported)
      }
    } catch let error as PasskeyError {
      log.info("passkey.failed", .flowID(flow.id), .step(flow.step?.name ?? ""), .errorCode(error.code))
      throw error
    }
    log.info("passkey.done", .flowID(flow.id), .step(flow.step?.name ?? ""))
    var all = values
    all[node.name] = credential
    return try await submit(flow, values: all)
  }

  /// Cancels the flow on the server, and removes its state from the store.
  public func cancel(_ flow: Flow) async throws {
    try await withSession(flow.type) { token in
      try await self.flows.cancel(flow, accessToken: token)
    }
  }

  /// Signs out. Read ``Session/signOut()``. The SDK also removes the state of the flows.
  @discardableResult
  public func signOut() async -> SignOutOutcome {
    await flows.clearAll(types: [.signIn, .registration, .verification, .recovery, .settings, .stepUp])
    return await session.signOut()
  }

  // MARK: Private

  /// Runs a request of a flow. A flow of a session (`settings`, `step_up`) sends the
  /// access token of the session on each request. After `401`, the SDK refreshes the
  /// token and sends the request one more time. The server stops a request without a
  /// valid token before it reads the values, thus a second request is safe.
  private func withSession<T: Sendable>(
    _ type: FlowType, _ request: @Sendable (String?) async throws -> T
  ) async throws -> T {
    guard type == .settings || type == .stepUp else {
      return try await request(nil)
    }
    let token = try await session.accessToken()
    do {
      return try await request(token)
    } catch let error as ProblemError where error.status == 401 {
      let fresh = try await session.tokenAfterUnauthorized(used: token)
      do {
        return try await request(fresh)
      } catch let error as ProblemError where error.status == 401 {
        try? await session.clear()
        throw SessionEndedError(code: "unauthenticated", traceID: error.traceID, status: 401)
      }
    }
  }

  private func completeIfCode(_ flow: Flow) async throws -> Flow {
    guard case .authorizationCode(let code, let state) = flow.result else { return flow }
    let context = try await flows.context(for: flow)
    if context.codeSent {
      // The SDK sent this code before, and the app stopped before the end of the
      // request. A second request with the code revokes the session: do not send it.
      try await flows.finish(flow)
      log.info("flow.code_already_sent", .flowID(flow.id))
      return flow
    }
    guard (state ?? "") == context.state else {
      try? await flows.finish(flow)
      log.error("flow.state_mismatch", .flowID(flow.id))
      throw ClientError(.stateMismatch, traceID: context.traceID)
    }
    try await flows.markCodeSent(flow)
    do {
      _ = try await session.exchange(
        code: code, codeVerifier: context.codeVerifier, nonce: context.nonce,
        redirectURI: context.redirectURI, traceID: context.traceID)
    } catch {
      try? await flows.finish(flow)
      throw error
    }
    try await flows.finish(flow)
    log.info("flow.completed", .flowID(flow.id), .flowType(flow.type.rawValue))
    return flow
  }
}
