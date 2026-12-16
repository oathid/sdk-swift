import Foundation
import OathIDTesting
import Testing

@testable import OathID

/// The contract test vectors of oathid/oathid (`api/vectors/`, SDK plan, section 5.2).
/// scripts/sync-api.sh copies them to `openapi/vectors/` together with the OpenAPI
/// documents of the same commit. Each test runs all vectors of one file, and reports each
/// difference with the ID of the vector.
@Suite("Contract vectors")
struct ContractVectorTests {
  // MARK: Files

  static let folder = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("openapi/vectors")

  static func file(_ name: String) throws -> [String: Any] {
    let data = try Data(contentsOf: folder.appendingPathComponent(name))
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw VectorError("\(name) is not a JSON object.")
    }
    return object
  }

  static func vectors(_ name: String) throws -> [[String: Any]] {
    let object = try file(name)
    guard object["format"] as? Int == 1 else { throw VectorError("\(name) does not have the format 1.") }
    guard let vectors = object["vectors"] as? [[String: Any]], !vectors.isEmpty else {
      throw VectorError("\(name) has no vectors.")
    }
    return vectors
  }

  @Test func indexHasTheKnownFormatAndAllFiles() throws {
    let index = try Self.file("index.json")
    // The test stops for a format that this SDK does not know (api/vectors/README.md).
    #expect(index["format"] as? Int == 1)
    let files = try #require(index["files"] as? [[String: Any]])
    for entry in files {
      let name = try #require(entry["name"] as? String)
      let count = try Self.vectors(name).count
      #expect(count == entry["vectors"] as? Int, "\(name)")
    }
    #expect(files.count >= 8)
  }

  // MARK: Responses

  @Test func flowsAndCompatibility() async throws {
    var count = 0
    for name in ["flows.json", "compat.json"] {
      for vector in try Self.vectors(name) {
        try await runResponse(vector)
        count += 1
      }
    }
    #expect(count > 50)
  }

  @Test func problems() async throws {
    for vector in try Self.vectors("problems.json") {
      try await runResponse(vector)
    }
  }

  private func runResponse(_ vector: [String: Any]) async throws {
    let id = vector["id"] as? String ?? "?"
    let source = vector["source"] as? String ?? "flow_api"
    let response = try mockResponse(vector)
    let expect = try #require(vector["expect"] as? [String: Any], "\(id)")
    let outcome = expect["outcome"] as? String
    let refreshFirst = expect["refresh_first"] as? Bool ?? false

    var result: Result<Flow, any Error>
    switch (source, refreshFirst) {
    case ("flow_api", false):
      result = await submitResult(response)
    case ("flow_api", true):
      result = await sessionReadResult(response)
    case ("token_endpoint", _):
      result = await refreshResult(response)
    case ("resource_server", _):
      result = await resourceResult(response)
    default:
      Issue.record("\(id): unknown source \(source)")
      return
    }

    switch (outcome, result) {
    case ("flow", .success(let flow)):
      try compareFlow(flow, expect: expect, body: vectorBody(vector), id: id)
    case ("error", .failure(let error)):
      compareError(error, expect: expect, id: id)
    case ("flow", .failure(let error)):
      Issue.record("\(id): expected a flow, got \(error)")
    case ("error", .success):
      Issue.record("\(id): expected an error, got a flow")
    default:
      Issue.record("\(id): unknown outcome \(outcome ?? "nil")")
    }
  }

  /// The submit of a flow: the decoder of the Flow API.
  private func submitResult(_ response: MockResponse) async -> Result<Flow, any Error> {
    do {
      let transport = MockTransport()
      transport.always("POST", "/v1/flows/flw_vector/submit", response)
      let store = InMemorySecureStore()
      let oathid = client(transport, store)
      let flow = try placeholderFlow(type: "sign_in", step: "identifier")
      try saveContext(store, flowID: "flw_vector", type: "sign_in", token: "ft")
      return .success(try await oathid.flows.submit(flow, values: [:], accessToken: nil))
    } catch {
      return .failure(error)
    }
  }

  /// A request of the session that gets the response two times, with a refresh between.
  private func sessionReadResult(_ response: MockResponse) async -> Result<Flow, any Error> {
    let transport = MockTransport()
    transport.always("GET", "/v1/session", response)
    transport.always(
      "POST", "/oauth2/token", Fixtures.tokenResponse(access: "at_2", refresh: "rt_2", idToken: nil))
    do {
      let store = InMemorySecureStore()
      try signIn(store, accessToken: "at_1", expiresIn: 600)
      _ = try await client(transport, store).session.info()
      return .failure(VectorError("no error"))
    } catch {
      let ok =
        transport.requests("GET", "/v1/session").count == 2
        && transport.requests("POST", "/oauth2/token").count == 1
      return .failure(ok ? error : VectorError("refresh_first: \(transport.requests.count) requests"))
    }
  }

  /// A refresh: the decoder of the token endpoint.
  private func refreshResult(_ response: MockResponse) async -> Result<Flow, any Error> {
    let transport = MockTransport()
    transport.always("POST", "/oauth2/token", response)
    do {
      let store = InMemorySecureStore()
      try signIn(store, accessToken: "at_1", expiresIn: -10)
      _ = try await client(transport, store).session.accessToken()
      return .failure(VectorError("no error"))
    } catch let error as SessionEndedError {
      return .failure(error)
    } catch {
      return .failure(error)
    }
  }

  /// A request to an API of the enterprise.
  private func resourceResult(_ response: MockResponse) async -> Result<Flow, any Error> {
    let transport = MockTransport()
    transport.always("GET", "/api/resource", response)
    do {
      let store = InMemorySecureStore()
      try signIn(store, accessToken: "at_1", expiresIn: 600)
      let url = try #require(URL(string: "https://api.example.com/api/resource"))
      _ = try await client(transport, store).session.send(URLRequest(url: url))
      return .failure(VectorError("no error"))
    } catch {
      return .failure(error)
    }
  }

  private func compareFlow(_ flow: Flow, expect: [String: Any], body: Any?, id: String) throws {
    let expected = try #require(expect["flow"] as? [String: Any], "\(id)")
    #expect(flow.id == expected["id"] as? String, "\(id): id")
    #expect(flow.type.rawValue == expected["type"] as? String, "\(id): type")
    #expect(flow.state.rawValue == expected["state"] as? String, "\(id): state")
    if let mode = expected["mode"] as? String { #expect(flow.mode.rawValue == mode, "\(id): mode") }
    #expect(flow.flowToken == expected["flow_token"] as? String, "\(id): flow_token")
    // The SDK never gives the CSRF token or the flow token in the JSON of the flow.
    #expect(flow.json["csrf_token"] == nil && flow.json["flow_token"] == nil, "\(id): secrets in json")
    if let step = expected["step"] as? [String: Any] {
      let actual = try #require(flow.step, "\(id): step")
      #expect(actual.name == step["name"] as? String, "\(id): step name")
      #expect(actual.messages.map(\.key) == step["messages"] as? [String], "\(id): step messages")
      let nodes = step["nodes"] as? [[String: Any]] ?? []
      #expect(actual.nodes.count == nodes.count, "\(id): node count")
      for (node, want) in zip(actual.nodes, nodes) {
        #expect(node.type == want["type"] as? String, "\(id): node type \(node.name)")
        #expect(node.name == want["name"] as? String, "\(id): node name")
        #expect(node.group == want["group"] as? String, "\(id): node group \(node.name)")
        #expect(
          node.messages.map(\.key) == want["messages"] as? [String], "\(id): node messages \(node.name)")
      }
    } else {
      #expect(flow.step == nil, "\(id): step")
    }
    if let result = expected["result"] as? String {
      #expect(flow.result?.type == result, "\(id): result")
    } else {
      #expect(flow.result == nil, "\(id): result")
    }
    for pointer in expect["unknown"] as? [String] ?? [] {
      let text = try #require(JSONPointer.value(pointer, in: body) as? String, "\(id): \(pointer)")
      #expect(keepsUnknown(flow, pointer: pointer, text: text), "\(id): unknown value at \(pointer)")
    }
  }

  /// True if the flow keeps the unknown value at the pointer as an unknown value with
  /// its text.
  private func keepsUnknown(_ flow: Flow, pointer: String, text: String) -> Bool {
    let parts = pointer.split(separator: "/").map(String.init)
    switch parts {
    case ["type"]: return flow.type.rawValue == text && flow.type != .signIn
    case ["state"]: return flow.state.rawValue == text
    case ["mode"]: return flow.mode.rawValue == text
    case ["result", "type"]:
      if case .unknown(let type, _) = flow.result { return type == text }
      return false
    case let path where path.count >= 4 && path[0] == "step" && path[1] == "nodes":
      guard let index = Int(path[2]), let node = flow.step?.nodes[safe: index] else { return false }
      switch (path[3], node) {
      case ("type", .unknown(let unknown)): return unknown.type == text
      case ("input_type", .input(let input)): return input.inputType.rawValue == text
      case ("mediation", .passkey(let passkey)): return passkey.mediation.rawValue == text
      case ("ceremony", .passkey(let passkey)): return passkey.ceremony.rawValue == text
      case ("messages", _):
        guard path.count == 6, let message = Int(path[4]), path[5] == "type" else { return false }
        return node.messages[safe: message]?.type.rawValue == text
      default: return false
      }
    default:
      return false
    }
  }

  private func compareError(_ error: any Error, expect: [String: Any], id: String) {
    let kinds = expect["error"] as? [String: Any]
    let native = kinds?["native"] as? String
    #expect(String(describing: type(of: error)) == native, "\(id): type \(type(of: error)), \(error)")
    guard let error = error as? any OathIDError else {
      Issue.record("\(id): \(error) is not an OathIDError")
      return
    }
    #expect(error.code == expect["code"] as? String, "\(id): code \(error.code)")
    #expect(error.status == expect["status"] as? Int, "\(id): status \(String(describing: error.status))")
    if let traceID = expect["trace_id"] as? String {
      #expect(error.traceID == traceID, "\(id): trace_id")
    }
    let retryAfter = (error as? RateLimitedError)?.retryAfter ?? (error as? EmailCodeLockedError)?.retryAfter
    #expect(retryAfter == expect["retry_after"] as? Int, "\(id): retry_after")
    let maxAge = (error as? ReauthenticationRequiredError)?.maxAge ?? (error as? StepUpRequiredError)?.maxAge
    #expect(maxAge == expect["max_age"] as? Int, "\(id): max_age")
    let acr = (error as? StepUpRequiredError).flatMap {
      $0.acrValues.isEmpty ? nil : $0.acrValues.joined(separator: " ")
    }
    #expect(acr == expect["acr_values"] as? String, "\(id): acr_values")
  }

  // MARK: Requests

  @Test func requests() async throws {
    for vector in try Self.vectors("requests.json") {
      let id = vector["id"] as? String ?? "?"
      let params = vector["params"] as? [String: Any] ?? [:]
      let expected = try #require(vector["request"] as? [String: Any], "\(id)")
      let request = try await send(
        operation: vector["operation"] as? String ?? "", params: params, expected: expected)
      guard let request else {
        Issue.record("\(id): the SDK sent no request")
        continue
      }
      compareRequest(request, expected: expected, id: id)
    }
  }

  /// Gives the params to the SDK, and returns the request of the operation.
  private func send(operation: String, params: [String: Any], expected: [String: Any]) async throws
    -> URLRequest?
  {
    let transport = MockTransport()
    let store = InMemorySecureStore()
    var configuration = Fixtures.configuration
    configuration.clientID = params["client_id"] as? String ?? "cli_sample"
    configuration.redirectURI = params["redirect_uri"] as? String
    configuration.locale = nil
    let verifier = params["code_verifier"] as? String ?? "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
    let secrets = FlowSecrets(
      verifier: verifier, state: params["state"] as? String, nonce: params["nonce"] as? String)
    transport.always("GET", "/.well-known/openid-configuration", .json(200, Fixtures.discovery))
    let oathid = OathIDClient(
      configuration: configuration, store: store, transport: transport, logSink: NoLogSink(),
      makeSecrets: { secrets }, deviceLocale: { nil })
    let accessToken = params["access_token"] as? String
    if let accessToken {
      try signIn(store, accessToken: accessToken, expiresIn: 600, configuration: configuration)
    }
    let flowID = params["flow_id"] as? String ?? "flw_vector"
    let path = expected["path"] as? String ?? ""
    let method = expected["method"] as? String ?? "GET"
    switch operation {
    case "startFlow":
      let type = params["type"] as? String ?? "sign_in"
      transport.always(
        "POST", "/v1/flows", .json(201, Fixtures.flow(id: flowID, type: type, flowToken: "ft")))
      let scopes = (params["scope"] as? String).map { $0.split(separator: " ").map(String.init) }
      let options = FlowStartOptions(
        acrValues: (params["acr_values"] as? String)?.split(separator: " ").map(String.init) ?? [],
        maxAge: params["max_age"] as? Int, scopes: scopes, locale: params["locale"] as? String)
      _ = try await oathid.start(FlowType(rawValue: type), options: options)
    case "getFlow", "submitFlow", "cancelFlow":
      // Each vector of a read, a submit or a cancel gives the type of its flow.
      let flowType = try #require(params["flow_type"] as? String, "\(operation): no parameter flow_type")
      let body = expected["body"] as? [String: Any]
      let stepName = body?["step"] as? String ?? "identifier"
      try saveContext(
        store, flowID: flowID, type: flowType, token: params["flow_token"] as? String ?? "ft",
        configuration: configuration)
      let flow = try placeholderFlow(id: flowID, type: flowType, step: stepName)
      transport.always(
        method, path,
        operation == "cancelFlow"
          ? .empty(204) : .json(200, Fixtures.flow(id: flowID, type: flowType, step: Fixtures.codeStep)))
      if operation == "getFlow" {
        _ = try await oathid.reload(flow)
      } else if operation == "cancelFlow" {
        try await oathid.cancel(flow)
      } else {
        let values = try JSONDecoder().decode(
          SubmitValues.self, from: JSONSerialization.data(withJSONObject: body?["values"] ?? [:]))
        _ = try await oathid.submit(flow, values: values)
      }
    case "getSession":
      transport.always(
        "GET", "/v1/session",
        .json(
          200, #"{"id":"ses_1","identity":{"id":"idn_1","traits":{},"identifiers":[]},"amr":[],"acr":"a"}"#))
      _ = try await oathid.session.info()
    case "deleteSession":
      transport.always("DELETE", "/v1/session", .empty(204))
      transport.always("POST", "/oauth2/revoke", .empty(200))
      await oathid.signOut()
    default:
      Issue.record("unknown operation \(operation)")
      return nil
    }
    return transport.requests(method, path).first
  }

  private func compareRequest(_ request: URLRequest, expected: [String: Any], id: String) {
    #expect(request.httpMethod == expected["method"] as? String, "\(id): method")
    #expect(request.url?.path == expected["path"] as? String, "\(id): path")
    for (name, rule) in expected["headers"] as? [String: [String: String]] ?? [:] {
      let value = request.value(forHTTPHeaderField: name)
      if let exact = rule["value"] {
        #expect(value == exact, "\(id): header \(name) is \(value ?? "absent")")
      } else if let pattern = rule["pattern"] {
        let matches = value.map { $0.range(of: pattern, options: .regularExpression) != nil } ?? false
        #expect(matches, "\(id): header \(name) is \(value ?? "absent")")
      }
    }
    for name in expected["absent_headers"] as? [String] ?? [] {
      #expect(request.value(forHTTPHeaderField: name) == nil, "\(id): header \(name) must be absent")
    }
    let body = expected["body"]
    if body == nil || body is NSNull {
      #expect(request.httpBody == nil || request.httpBody?.isEmpty == true, "\(id): body")
    } else {
      #expect(
        canonical(request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) })
          == canonical(body), "\(id): body")
    }
  }

  // MARK: Behavior

  @Test func pkce() throws {
    for vector in try Self.vectors("pkce.json") {
      let id = vector["id"] as? String ?? "?"
      var verifier = vector["code_verifier"] as? String ?? ""
      if let octets = vector["verifier_octets"] as? String {
        verifier = Base64URL.encode(try #require(Data(hex: octets), "\(id)"))
        #expect(verifier == vector["code_verifier"] as? String, "\(id): verifier")
      }
      #expect(PKCE(verifier: verifier).challenge == vector["code_challenge"] as? String, "\(id)")
      #expect(vector["code_challenge_method"] as? String == "S256", "\(id)")
    }
  }

  @Test func base64url() throws {
    for vector in try Self.vectors("base64url.json") {
      let id = vector["id"] as? String ?? "?"
      let text = vector["base64url"] as? String ?? ""
      if vector["valid"] as? Bool == true {
        let bytes = try #require(Data(hex: vector["bytes"] as? String ?? ""), "\(id)")
        #expect(Base64URL.encode(bytes) == text, "\(id): encode")
        #expect(Base64URL.decode(text) == bytes, "\(id): decode")
      } else {
        #expect(Base64URL.decode(text) == nil, "\(id): the decode must fail")
      }
    }
  }

  @Test func webauthn() throws {
    for vector in try Self.vectors("webauthn.json") {
      let id = vector["id"] as? String ?? "?"
      let json = vector["json"] ?? [:]
      let binary = vector["binary"] as? [[String: Any]] ?? []
      func bytes(_ pointer: String) throws -> Data {
        let item = try #require(binary.first { $0["pointer"] as? String == pointer }, "\(id): \(pointer)")
        return try #require(Data(hex: item["bytes"] as? String ?? ""), "\(id): \(pointer)")
      }
      switch vector["kind"] as? String {
      case "request_options", "creation_options":
        for item in binary {
          let pointer = item["pointer"] as? String ?? ""
          let text = try #require(JSONPointer.value(pointer, in: json) as? String, "\(id): \(pointer)")
          #expect(Base64URL.decode(text) == Data(hex: item["bytes"] as? String ?? ""), "\(id): \(pointer)")
        }
        let isCreate = vector["kind"] as? String == "creation_options"
        let nodeJSON: [String: Any] = [
          "type": "passkey", "name": id.hasSuffix("security_key") ? "security_key" : "passkey",
          "ceremony": isCreate ? "create" : "get", "mediation": "optional", "options": json, "messages": [],
        ]
        let node = try JSONDecoder().decode(
          PasskeyNode.self, from: JSONSerialization.data(withJSONObject: nodeJSON))
        if isCreate {
          let request = try PasskeyCreationRequest(node: node)
          #expect(request.challenge == (try bytes("/challenge")), "\(id): challenge")
          if binary.contains(where: { $0["pointer"] as? String == "/user/id" }) {
            #expect(request.userID == (try bytes("/user/id")), "\(id): user id")
          }
          for (index, credential) in request.excludeCredentials.enumerated() {
            #expect(
              credential.id == (try bytes("/excludeCredentials/\(index)/id")), "\(id): exclude \(index)")
          }
        } else {
          let request = try PasskeyAssertionRequest(node: node)
          #expect(request.challenge == (try bytes("/challenge")), "\(id): challenge")
          for (index, credential) in request.allowCredentials.enumerated() {
            #expect(credential.id == (try bytes("/allowCredentials/\(index)/id")), "\(id): allow \(index)")
          }
        }
      case "registration":
        let object = json as? [String: Any] ?? [:]
        let response = object["response"] as? [String: Any] ?? [:]
        let made = PasskeyCredentialJSON.registration(
          credentialID: try bytes("/rawId"), clientDataJSON: try bytes("/response/clientDataJSON"),
          attestationObject: try bytes("/response/attestationObject"),
          transports: response["transports"] as? [String] ?? [],
          attachment: object["authenticatorAttachment"] as? String)
        compareMembers(made, json, id: id)
      case "assertion":
        let object = json as? [String: Any] ?? [:]
        let made = PasskeyCredentialJSON.assertion(
          credentialID: try bytes("/rawId"), clientDataJSON: try bytes("/response/clientDataJSON"),
          authenticatorData: try bytes("/response/authenticatorData"),
          signature: try bytes("/response/signature"),
          userHandle: try? bytes("/response/userHandle"),
          attachment: object["authenticatorAttachment"] as? String)
        compareMembers(made, json, id: id)
      default:
        Issue.record("\(id): unknown kind")
      }
    }
  }

  @Test func wwwAuthenticate() throws {
    for vector in try Self.vectors("www-authenticate.json") {
      let id = vector["id"] as? String ?? "?"
      let lines = vector["headers"] as? [String] ?? []
      let expect = vector["expect"] as? [String: Any] ?? [:]
      // Two or more header lines are one list (RFC 9110, section 5.3).
      let challenge = lines.isEmpty ? nil : StepUpChallenge.parse(header: lines.joined(separator: ", "))
      #expect((challenge != nil) == (expect["step_up"] as? Bool ?? false), "\(id): step_up")
      let acr = challenge.flatMap { $0.acrValues.isEmpty ? nil : $0.acrValues.joined(separator: " ") }
      if challenge != nil {
        #expect(acr == expect["acr_values"] as? String, "\(id): acr_values")
        #expect(challenge?.maxAge == expect["max_age"] as? Int, "\(id): max_age")
      }
    }
  }

  // MARK: Helpers

  private func client(_ transport: MockTransport, _ store: InMemorySecureStore) -> OathIDClient {
    transport.always("GET", "/.well-known/openid-configuration", .json(200, Fixtures.discovery))
    return OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: transport, logSink: NoLogSink())
  }

  private func signIn(
    _ store: InMemorySecureStore, accessToken: String, expiresIn: TimeInterval,
    configuration: OathIDConfiguration = Fixtures.configuration
  ) throws {
    let idToken = Fixtures.idToken(nonce: "n")
    let tokens = TokenSet(
      accessToken: accessToken, refreshToken: "rt_1", idToken: idToken, tokenType: "Bearer", scope: nil,
      expiresAt: Date().addingTimeInterval(expiresIn), claims: try IDTokenValidator.claims(of: idToken))
    try store.write(try JSONEncoder().encode(tokens), for: configuration.storeKey("tokens"))
  }

  private func saveContext(
    _ store: InMemorySecureStore, flowID: String, type: String, token: String,
    configuration: OathIDConfiguration = Fixtures.configuration
  ) throws {
    let context = FlowContext(
      flowID: flowID, flowType: type, flowToken: token, codeVerifier: "v", state: "s", nonce: "n",
      redirectURI: nil, expiresAt: Date().addingTimeInterval(600), traceID: Trace.newTraceID())
    try store.write(try JSONEncoder().encode(context), for: configuration.storeKey("flow.\(type)"))
  }

  private func placeholderFlow(id: String = "flw_vector", type: String, step: String) throws -> Flow {
    let text = Fixtures.flow(id: id, type: type, step: #"{"name":"\#(step)","nodes":[],"messages":[]}"#)
    return try JSONDecoder().decode(Flow.self, from: Data(text.utf8))
  }

  private func vectorBody(_ vector: [String: Any]) -> Any? {
    (vector["response"] as? [String: Any])?["body"]
  }

  private func mockResponse(_ vector: [String: Any]) throws -> MockResponse {
    let response = try #require(vector["response"] as? [String: Any])
    let status = try #require(response["status"] as? Int)
    let headers = response["headers"] as? [String: String] ?? [:]
    var body = Data()
    if let object = response["body"], !(object is NSNull) {
      body = try JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed])
    } else if let text = response["body_text"] as? String {
      body = Data(text.utf8)
    }
    return MockResponse(status: status, headers: headers, body: body)
  }

  private func compareMembers(_ made: JSONValue, _ expected: Any, id: String) {
    guard let object = expected as? [String: Any] else { return }
    for (key, value) in object {
      let actual = canonical(
        made[key].flatMap {
          try? JSONSerialization.jsonObject(with: JSONEncoder().encode($0), options: .fragmentsAllowed)
        })
      #expect(actual == canonical(value), "\(id): member \(key)")
    }
  }

  private func canonical(_ value: Any?) -> String {
    guard let value, !(value is NSNull) else { return "null" }
    guard
      let data = try? JSONSerialization.data(
        withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
    else {
      return "\(value)"
    }
    return String(decoding: data, as: UTF8.self)
  }
}

struct VectorError: Error, CustomStringConvertible {
  let description: String
  init(_ description: String) { self.description = description }
}

/// JSON Pointer (RFC 6901).
enum JSONPointer {
  static func value(_ pointer: String, in document: Any?) -> Any? {
    var current = document
    for raw in pointer.split(separator: "/", omittingEmptySubsequences: false).dropFirst() {
      let token = raw.replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~")
      if let object = current as? [String: Any] {
        current = object[token]
      } else if let array = current as? [Any], let index = Int(token), index < array.count {
        current = array[index]
      } else {
        return nil
      }
    }
    return current
  }
}

extension Data {
  init?(hex: String) {
    guard hex.count % 2 == 0 else { return nil }
    var data = Data()
    var index = hex.startIndex
    while index < hex.endIndex {
      let next = hex.index(index, offsetBy: 2)
      guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
      data.append(byte)
      index = next
    }
    self = data
  }
}

extension Array {
  subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}
