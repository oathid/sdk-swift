import Foundation

/// The options of a flow start.
public struct FlowStartOptions: Sendable, Hashable {
  /// The requested `acr` values, in the sequence of preference, for example
  /// `urn:oathid:aal2`. For the `sign_in` and `step_up` flows.
  public var acrValues: [String]
  /// The maximum age of the last authentication, in seconds. For the `step_up` flow.
  public var maxAge: Int?
  /// The scopes of the authorization code. `nil` gives the scopes of the configuration.
  public var scopes: [String]?
  /// The locale of the flow (BCP 47). `nil` gives the first preferred language of the
  /// device.
  public var locale: String?

  public init(acrValues: [String] = [], maxAge: Int? = nil, scopes: [String]? = nil, locale: String? = nil) {
    self.acrValues = acrValues
    self.maxAge = maxAge
    self.scopes = scopes
    self.locale = locale
  }
}

/// The values of a submit, by node name.
public typealias SubmitValues = [String: JSONValue]

/// The state of an active native flow that the SDK keeps in the secure store: the flow
/// token, the PKCE verifier, `state` and `nonce`. Thus a flow continues after the
/// operating system stops the app.
struct FlowContext: Codable, Sendable, Equatable {
  let flowID: String
  let flowType: String
  let flowToken: String
  let codeVerifier: String
  let state: String
  let nonce: String
  let redirectURI: String?
  let expiresAt: Date
  let traceID: String
  /// True after the SDK sent the authorization code to the token endpoint. A code works
  /// one time: the server revokes the session when a used code comes back.
  var codeSent: Bool = false

  enum CodingKeys: String, CodingKey {
    case flowID, flowType, flowToken, codeVerifier, state, nonce, redirectURI, expiresAt, traceID, codeSent
  }

  init(
    flowID: String, flowType: String, flowToken: String, codeVerifier: String, state: String, nonce: String,
    redirectURI: String?, expiresAt: Date, traceID: String
  ) {
    self.flowID = flowID
    self.flowType = flowType
    self.flowToken = flowToken
    self.codeVerifier = codeVerifier
    self.state = state
    self.nonce = nonce
    self.redirectURI = redirectURI
    self.expiresAt = expiresAt
    self.traceID = traceID
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    flowID = try container.decode(String.self, forKey: .flowID)
    flowType = try container.decode(String.self, forKey: .flowType)
    flowToken = try container.decode(String.self, forKey: .flowToken)
    codeVerifier = try container.decode(String.self, forKey: .codeVerifier)
    state = try container.decode(String.self, forKey: .state)
    nonce = try container.decode(String.self, forKey: .nonce)
    redirectURI = try container.decodeIfPresent(String.self, forKey: .redirectURI)
    expiresAt = try container.decode(Date.self, forKey: .expiresAt)
    traceID = try container.decode(String.self, forKey: .traceID)
    codeSent = try container.decodeIfPresent(Bool.self, forKey: .codeSent) ?? false
  }
}

/// The secret values of a flow start: the PKCE verifier, `state` and `nonce`. The
/// default comes from the random source of the platform. A contract test gives fixed
/// values.
struct FlowSecrets: Sendable {
  let verifier: String
  let state: String?
  let nonce: String?

  static func random() throws -> FlowSecrets {
    FlowSecrets(verifier: try PKCE.make().verifier, state: try Random.token(16), nonce: try Random.token(16))
  }
}

/// The values that a start of each flow type sends (contract vectors, requests.json):
/// - A flow with an authorization code (`sign_in`, `registration`, `recovery`,
///   `step_up`): PKCE, `state`, `nonce`, the scope and the redirect URI.
/// - `verification`: PKCE only. The result is a redirect.
/// - `settings`: no PKCE. The flow belongs to the session, and gives no code.
enum StartValues {
  static func sendsPKCE(_ type: FlowType) -> Bool { type != .settings }
  static func sendsCodeParameters(_ type: FlowType) -> Bool { type != .settings && type != .verification }
}

/// The body of `POST /v1/flows` in native mode.
struct StartFlowBody: Encodable {
  let type: String
  let mode = "native"
  let clientID: String
  let locale: String?
  let codeChallenge: String?
  let codeChallengeMethod: String?
  let scope: String?
  let state: String?
  let nonce: String?
  let redirectURI: String?
  let acrValues: String?
  let maxAge: Int?

  enum CodingKeys: String, CodingKey {
    case type, mode, locale, scope, state, nonce
    case clientID = "client_id"
    case codeChallenge = "code_challenge"
    case codeChallengeMethod = "code_challenge_method"
    case redirectURI = "redirect_uri"
    case acrValues = "acr_values"
    case maxAge = "max_age"
  }
}

/// The body of `POST /v1/flows/{flow_id}/submit`.
struct SubmitBody: Encodable {
  let step: String
  let values: SubmitValues
}

/// The flow client of native mode (API design, section 3). One active flow for each
/// flow type: a new start of a type replaces the flow of that type.
actor FlowEngine {
  static let flowTokenHeader = "X-OathID-Flow-Token"

  private let configuration: OathIDConfiguration
  private let api: APIClient
  private let store: any SecureStore
  private let log: any LogSink
  private var cache: [String: FlowContext] = [:]

  private let makeSecrets: @Sendable () throws -> FlowSecrets
  private let deviceLocale: @Sendable () -> String?

  init(
    configuration: OathIDConfiguration, api: APIClient, store: any SecureStore, log: any LogSink,
    makeSecrets: @escaping @Sendable () throws -> FlowSecrets = FlowSecrets.random,
    deviceLocale: @escaping @Sendable () -> String? = { DeviceLocale.preferred() }
  ) {
    self.configuration = configuration
    self.api = api
    self.store = store
    self.log = log
    self.makeSecrets = makeSecrets
    self.deviceLocale = deviceLocale
  }

  // MARK: Flow requests

  /// Starts a native flow with a new PKCE pair, `state` and `nonce`. The `settings` and
  /// `step_up` flows send the access token of the session.
  func start(_ type: FlowType, options: FlowStartOptions, accessToken: String?) async throws -> Flow {
    if let previous = try loadContext(type: type.rawValue) {
      await cancelQuietly(previous, accessToken: accessToken)
    }
    let secrets = try makeSecrets()
    let pkce = PKCE(verifier: secrets.verifier)
    let withPKCE = StartValues.sendsPKCE(type)
    let withCode = StartValues.sendsCodeParameters(type)
    let traceID = Trace.newTraceID()
    let body = StartFlowBody(
      type: type.rawValue,
      clientID: configuration.clientID,
      locale: options.locale ?? configuration.locale ?? deviceLocale(),
      codeChallenge: withPKCE ? pkce.challenge : nil,
      codeChallengeMethod: withPKCE ? pkce.method : nil,
      scope: withCode ? (options.scopes ?? configuration.scopes).joined(separator: " ") : nil,
      state: withCode ? secrets.state : nil,
      nonce: withCode ? secrets.nonce : nil,
      redirectURI: withCode ? configuration.redirectURI : nil,
      acrValues: options.acrValues.isEmpty ? nil : options.acrValues.joined(separator: " "),
      maxAge: options.maxAge)
    var headers: [String: String] = [:]
    if let accessToken {
      headers["Authorization"] = "Bearer \(accessToken)"
    }
    let response = try await api.sendJSON(
      method: "POST", url: api.url("/v1/flows"), json: body, headers: headers, traceID: traceID)
    guard response.status == 201 || response.status == 200 else {
      let error = response.error()
      log.error(
        "flow.start_failed", .flowType(type.rawValue), .status(response.status), .errorCode(error.code))
      throw error
    }
    let flow = try api.decode(Flow.self, from: response)
    guard let flowToken = flow.flowToken, !flowToken.isEmpty else {
      log.error("flow.no_flow_token", .flowID(flow.id), .traceID(traceID))
      throw ClientError(.invalidResponse, traceID: traceID)
    }
    let context = FlowContext(
      flowID: flow.id, flowType: type.rawValue, flowToken: flowToken, codeVerifier: pkce.verifier,
      state: secrets.state ?? "", nonce: secrets.nonce ?? "",
      redirectURI: withCode ? configuration.redirectURI : nil,
      expiresAt: flow.expiresAt, traceID: traceID)
    try saveContext(context)
    log.info("flow.started", .flowID(flow.id), .flowType(type.rawValue), .step(flow.step?.name ?? ""))
    return flow
  }

  /// The active flow of the type, read again from the server, or `nil` if the SDK has
  /// no active flow of that type. Use it after a restart of the app.
  func resume(_ type: FlowType, accessToken: String?) async throws -> Flow? {
    guard let context = try loadContext(type: type.rawValue) else { return nil }
    if context.expiresAt < Date() {
      try deleteContext(type: type.rawValue)
      log.info("flow.resume_expired", .flowID(context.flowID), .flowType(type.rawValue))
      return nil
    }
    do {
      let flow = try await get(context, accessToken: accessToken)
      log.info("flow.resumed", .flowID(flow.id), .flowType(type.rawValue), .step(flow.step?.name ?? ""))
      return flow
    } catch is FlowExpiredError {
      try deleteContext(type: type.rawValue)
      return nil
    } catch let error as ProblemError where error.status == 404 {
      // The server has no flow with this ID: get() removed the state.
      return nil
    }
  }

  /// Reads the current state of the flow.
  func reload(_ flow: Flow, accessToken: String?) async throws -> Flow {
    try await get(try requireContext(flow), accessToken: accessToken)
  }

  /// True if the store has the state of an active flow of the type.
  func hasFlow(_ type: FlowType) throws -> Bool {
    try loadContext(type: type.rawValue) != nil
  }

  /// Sends the values of the current step. A `400` with the flow returns the flow, with
  /// the messages in the nodes.
  func submit(_ flow: Flow, values: SubmitValues, accessToken: String?) async throws -> Flow {
    let context = try requireContext(flow)
    guard let step = flow.step else { throw ClientError(.noStep) }
    let response = try await api.sendJSON(
      method: "POST", url: api.url("/v1/flows/\(pathEscape(flow.id))/submit"),
      json: SubmitBody(step: step.name, values: values),
      headers: headers(context, accessToken: accessToken), traceID: context.traceID)
    if (200..<300).contains(response.status) && response.status != 204
      || (response.status == 400 && !response.isProblem)
    {
      let next: Flow
      do {
        next = try api.decode(Flow.self, from: response)
      } catch {
        if response.status == 400 { throw response.error() }
        throw error
      }
      try afterResponse(next, context: context)
      log.info(
        response.status == 400 ? "flow.step_invalid" : "flow.step_done", .flowID(next.id),
        .step(step.name), .status(response.status), .result(next.result?.type ?? ""))
      return next
    }
    let error = response.error()
    if error is FlowExpiredError {
      try deleteContext(type: context.flowType)
    }
    log.error(
      "flow.submit_failed", .flowID(flow.id), .step(step.name), .status(response.status),
      .errorCode(error.code))
    throw error
  }

  /// Cancels the flow and removes its state from the store.
  func cancel(_ flow: Flow, accessToken: String?) async throws {
    guard let context = try loadContext(type: flow.type.rawValue), context.flowID == flow.id else {
      return
    }
    defer { try? deleteContext(type: context.flowType) }
    let response = try await api.send(
      method: "DELETE", url: api.url("/v1/flows/\(pathEscape(flow.id))"),
      headers: headers(context, accessToken: accessToken), traceID: context.traceID)
    guard
      response.status == 204 || response.status == 200 || response.status == 404
        || response.status == 410
    else {
      throw response.error()
    }
    log.info("flow.cancelled", .flowID(flow.id))
  }

  // MARK: State for the token request

  /// The stored state of the flow, for the token request after an `authorization_code`
  /// result.
  func context(for flow: Flow) throws -> FlowContext {
    try requireContext(flow)
  }

  /// Records in the store that the SDK sends the authorization code of the flow now.
  /// The store must have this record before the token request: after a stop of the app
  /// during the request, ``OathIDClient/resume(_:)`` does not send the code again.
  func markCodeSent(_ flow: Flow) throws {
    var context = try requireContext(flow)
    context.codeSent = true
    try saveContext(context)
  }

  /// Removes the stored state of the flow.
  func finish(_ flow: Flow) throws {
    if let context = try loadContext(type: flow.type.rawValue), context.flowID == flow.id {
      try deleteContext(type: context.flowType)
    }
  }

  /// Removes the stored state of all flows of the client.
  func clearAll(types: [FlowType]) {
    for type in types {
      try? deleteContext(type: type.rawValue)
    }
  }

  // MARK: Private

  /// The headers of a request of an active flow: the flow token, and for a flow of a
  /// session (`settings`, `step_up`) the access token. The flow belongs to the session.
  private func headers(_ context: FlowContext, accessToken: String?) -> [String: String] {
    var headers = [Self.flowTokenHeader: context.flowToken]
    if let accessToken {
      headers["Authorization"] = "Bearer \(accessToken)"
    }
    return headers
  }

  private func get(_ context: FlowContext, accessToken: String?) async throws -> Flow {
    let response = try await api.send(
      method: "GET", url: api.url("/v1/flows/\(pathEscape(context.flowID))"),
      headers: headers(context, accessToken: accessToken), traceID: context.traceID)
    guard (200..<300).contains(response.status), response.status != 204 else {
      let error = response.error()
      if error is FlowExpiredError || response.status == 404 {
        try deleteContext(type: context.flowType)
      }
      throw error
    }
    let flow = try api.decode(Flow.self, from: response)
    try afterResponse(flow, context: context)
    return flow
  }

  /// Keeps the state while the flow is active, and while it has an
  /// `authorization_code` result for the token request. Removes it for each other end.
  private func afterResponse(_ flow: Flow, context: FlowContext) throws {
    if case .authorizationCode = flow.result { return }
    if flow.result != nil || flow.state != .active {
      try deleteContext(type: context.flowType)
    }
  }

  private func cancelQuietly(_ context: FlowContext, accessToken: String?) async {
    _ = try? await api.send(
      method: "DELETE", url: api.url("/v1/flows/\(pathEscape(context.flowID))"),
      headers: headers(context, accessToken: accessToken), traceID: context.traceID)
    try? deleteContext(type: context.flowType)
  }

  private func requireContext(_ flow: Flow) throws -> FlowContext {
    guard let context = try loadContext(type: flow.type.rawValue), context.flowID == flow.id else {
      throw ClientError(.flowNotFound)
    }
    return context
  }

  private func key(type: String) -> String {
    configuration.storeKey("flow.\(type)")
  }

  private func loadContext(type: String) throws -> FlowContext? {
    if let cached = cache[type] { return cached }
    let data: Data?
    do {
      data = try store.read(key(type: type))
    } catch {
      throw ClientError(.storeFailed)
    }
    guard let data else { return nil }
    guard let context = try? JSONDecoder().decode(FlowContext.self, from: data) else {
      try? store.delete(key(type: type))
      return nil
    }
    cache[type] = context
    return context
  }

  private func saveContext(_ context: FlowContext) throws {
    do {
      try store.write(try JSONEncoder().encode(context), for: key(type: context.flowType))
    } catch {
      throw ClientError(.storeFailed)
    }
    cache[context.flowType] = context
  }

  private func deleteContext(type: String) throws {
    cache[type] = nil
    do {
      try store.delete(key(type: type))
    } catch {
      throw ClientError(.storeFailed)
    }
  }
}

/// Escapes a path segment, for example a flow ID.
func pathEscape(_ segment: String) -> String {
  var allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
  allowed.insert(charactersIn: "-._~")
  return segment.addingPercentEncoding(withAllowedCharacters: allowed) ?? segment
}
