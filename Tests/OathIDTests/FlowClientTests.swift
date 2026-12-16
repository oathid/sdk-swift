import Foundation
import Testing

@testable import OathID

@Suite("Flow client in native mode")
struct FlowClientTests {
  private func client(
    _ server: FakeSignInServer, store: MemoryStore = MemoryStore(), log: CapturingLogSink = CapturingLogSink()
  )
    -> OathIDClient
  {
    OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: server.transport, logSink: log)
  }

  @Test func startSendsTheNativeRequest() async throws {
    let server = FakeSignInServer()
    let oathid = client(server)
    let flow = try await oathid.start(
      .signIn, options: FlowStartOptions(acrValues: ["urn:oathid:aal2"], locale: "fr-CA"))
    #expect(flow.step?.name == "identifier")
    let body = server.startRequest
    #expect(body["type"] as? String == "sign_in")
    #expect(body["mode"] as? String == "native")
    #expect(body["client_id"] as? String == "cli_app")
    #expect(body["code_challenge_method"] as? String == "S256")
    #expect((body["code_challenge"] as? String)?.count == 43)
    #expect(body["scope"] as? String == "openid offline_access")
    #expect(body["locale"] as? String == "fr-CA")
    #expect(body["acr_values"] as? String == "urn:oathid:aal2")
    #expect((body["state"] as? String)?.isEmpty == false)
    #expect((body["nonce"] as? String)?.isEmpty == false)
    #expect(body["redirect_uri"] == nil)
    let request = try #require(server.transport.requests("POST", "/v1/flows").first)
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
  }

  @Test func eachRequestHasTraceparent() async throws {
    let server = FakeSignInServer()
    let oathid = client(server)
    var flow = try await oathid.start(.signIn)
    flow = try await oathid.submit(
      flow, values: ["identifier": .string(server.email), "method": "email_code"])
    let flowRequests = server.transport.requests.filter { $0.url?.path.hasPrefix("/v1/flows") == true }
    #expect(flowRequests.count == 2)
    let pattern = /^00-([0-9a-f]{32})-([0-9a-f]{16})-01$/
    var traceIDs: Set<String> = []
    for request in server.transport.requests {
      let header = try #require(request.value(forHTTPHeaderField: "traceparent"))
      let match = try #require(header.wholeMatch(of: pattern))
      if request.url?.path.hasPrefix("/v1/flows") == true {
        traceIDs.insert(String(match.1))
      }
    }
    // All requests of one flow have the same trace ID.
    #expect(traceIDs.count == 1)
  }

  @Test func submitSendsTheFlowTokenAndTheStep() async throws {
    let server = FakeSignInServer()
    let oathid = client(server)
    let flow = try await oathid.start(.signIn)
    let next = try await oathid.submit(
      flow, values: ["identifier": .string(server.email), "method": "email_code"])
    #expect(next.step?.name == "code")
    let request = try #require(server.transport.requests("POST", "/v1/flows/flw_01/submit").first)
    #expect(request.value(forHTTPHeaderField: "X-OathID-Flow-Token") == server.flowToken)
    #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
    let body = request.jsonBody
    #expect(body["step"] as? String == "identifier")
    #expect((body["values"] as? [String: Any])?["method"] as? String == "email_code")
  }

  @Test func submitWithButton() async throws {
    let server = FakeSignInServer()
    let oathid = client(server)
    let flow = try await oathid.start(.signIn)
    guard case .button(let button) = try #require(flow.step?.node(named: "method")) else {
      Issue.record("No button.")
      return
    }
    _ = try await oathid.submit(flow, button: button, values: ["identifier": .string(server.email)])
    let body = try #require(server.transport.requests("POST", "/v1/flows/flw_01/submit").first).jsonBody
    #expect((body["values"] as? [String: Any])?["method"] as? String == "email_code")
  }

  @Test func invalidValuesReturnTheFlowWithMessages() async throws {
    let server = FakeSignInServer()
    let oathid = client(server)
    var flow = try await oathid.start(.signIn)
    flow = try await oathid.submit(
      flow, values: ["identifier": .string(server.email), "method": "email_code"])
    let again = try await oathid.submit(flow, values: ["code": "000000"])
    #expect(again.hasErrors)
    #expect(again.messages(ofType: .error).first?.key == "error.code_invalid")
  }

  @Test func fullSignInStoresTheTokens() async throws {
    let server = FakeSignInServer()
    let store = MemoryStore()
    let oathid = client(server, store: store)
    var flow = try await oathid.start(.signIn)
    flow = try await oathid.submit(
      flow, values: ["identifier": .string(server.email), "method": "email_code"])
    flow = try await oathid.submit(flow, values: ["code": .string(server.code)])
    guard case .authorizationCode = flow.result else {
      Issue.record("No authorization code.")
      return
    }
    #expect(try await oathid.session.accessToken() == server.accessToken)
    #expect(await oathid.session.isSignedIn)
    let credentials = try #require(try await oathid.session.credentials())
    #expect(credentials.idToken?.subject == "idn_01")
    #expect(credentials.canRefresh)
    // The flow state is removed after the token request.
    #expect(store.keys == [Fixtures.configuration.storeKey("tokens")])
    let form = try #require(server.transport.requests("POST", "/oauth2/token").first).formBody
    #expect(form["client_id"] == "cli_app")
    #expect(form["redirect_uri"] == nil)
  }

  @Test func flowContinuesAfterARestartOfTheApp() async throws {
    let server = FakeSignInServer()
    let store = MemoryStore()
    var flow = try await client(server, store: store).start(.signIn)
    flow = try await client(server, store: store).submit(
      flow, values: ["identifier": .string(server.email), "method": "email_code"])
    #expect(flow.step?.name == "code")
    // A new client with the same store: the app restarted.
    let restarted = client(server, store: store)
    let resumed = try #require(try await restarted.resume(.signIn))
    #expect(resumed.id == "flw_01")
    #expect(resumed.step?.name == "code")
    let get = try #require(server.transport.requests("GET", "/v1/flows/flw_01").first)
    #expect(get.value(forHTTPHeaderField: "X-OathID-Flow-Token") == server.flowToken)
    let done = try await restarted.submit(resumed, values: ["code": .string(server.code)])
    #expect(done.result?.type == "authorization_code")
    #expect(try await restarted.session.accessToken() == server.accessToken)
  }

  @Test func resumeWithoutAFlowGivesNil() async throws {
    let server = FakeSignInServer()
    #expect(try await client(server).resume(.signIn) == nil)
  }

  @Test func resumeOfAnExpiredFlowRemovesItsState() async throws {
    let server = FakeSignInServer()
    let store = MemoryStore()
    _ = try await client(server, store: store).start(.signIn)
    server.transport.once("GET", "/v1/flows/flw_01", .problem(410, code: "flow_expired"))
    #expect(try await client(server, store: store).resume(.signIn) == nil)
    #expect(store.keys.isEmpty)
  }

  @Test func storedStateWithoutCodeSentIsRemoved() async throws {
    let server = FakeSignInServer()
    let store = MemoryStore()
    let key = Fixtures.configuration.storeKey("flow.sign_in")
    let context = FlowContext(
      flowID: "flw_01", flowType: "sign_in", flowToken: "ft", codeVerifier: "v", state: "s", nonce: "n",
      redirectURI: nil, expiresAt: Date().addingTimeInterval(600), traceID: "t")
    var object = try #require(
      try JSONSerialization.jsonObject(with: JSONEncoder().encode(context)) as? [String: Any])
    #expect(object.removeValue(forKey: "codeSent") != nil)
    try store.write(try JSONSerialization.data(withJSONObject: object), for: key)
    #expect(try await client(server, store: store).resume(.signIn) == nil)
    #expect(store.keys.isEmpty)
  }

  @Test func newStartReplacesTheFlowOfTheSameType() async throws {
    let server = FakeSignInServer()
    server.transport.always("DELETE", "/v1/flows/flw_01", .empty(204))
    let oathid = client(server)
    _ = try await oathid.start(.signIn)
    _ = try await oathid.start(.signIn)
    #expect(server.transport.requests("DELETE", "/v1/flows/flw_01").count == 1)
  }

  @Test func cancelRemovesTheState() async throws {
    let server = FakeSignInServer()
    server.transport.always("DELETE", "/v1/flows/flw_01", .empty(204))
    let store = MemoryStore()
    let oathid = client(server, store: store)
    let flow = try await oathid.start(.signIn)
    try await oathid.cancel(flow)
    #expect(store.keys.isEmpty)
    let request = try #require(server.transport.requests("DELETE", "/v1/flows/flw_01").first)
    #expect(request.value(forHTTPHeaderField: "X-OathID-Flow-Token") == server.flowToken)
    await #expect(throws: ClientError.self) { try await oathid.submit(flow, values: [:]) }
  }

  @Test func stateMismatchStopsTheTokenRequest() async throws {
    let server = FakeSignInServer()
    server.transport.once(
      "POST", "/v1/flows/flw_01/submit",
      .json(
        200,
        Fixtures.flow(
          state: "completed", step: "null",
          result: #"{"type":"authorization_code","code":"ac_secret_code","state":"other"}"#)))
    let oathid = client(server)
    let flow = try await oathid.start(.signIn)
    await #expect {
      try await oathid.submit(flow, values: ["identifier": "x"])
    } throws: { error in
      (error as? ClientError)?.reason == .stateMismatch
    }
    #expect(server.transport.requests("POST", "/oauth2/token").isEmpty)
    #expect(await oathid.session.isSignedIn == false)
  }

  @Test func settingsFlowSendsTheAccessToken() async throws {
    let server = FakeSignInServer()
    let oathid = client(server)
    var flow = try await oathid.start(.signIn)
    flow = try await oathid.submit(
      flow, values: ["identifier": .string(server.email), "method": "email_code"])
    _ = try await oathid.submit(flow, values: ["code": .string(server.code)])
    _ = try await oathid.start(.settings)
    let request = try #require(server.transport.requests("POST", "/v1/flows").last)
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(server.accessToken)")
    #expect(server.startRequest["type"] as? String == "settings")
  }

  @Test func settingsFlowWithoutASessionFails() async {
    let server = FakeSignInServer()
    await #expect(throws: SessionEndedError.self) { try await client(server).start(.settings) }
    #expect(server.transport.requests("POST", "/v1/flows").isEmpty)
  }

  @Test func issuerWithAPath() async throws {
    let transport = MockTransport()
    transport.always("POST", "/t/shop/v1/flows", .json(201, Fixtures.flow(flowToken: "ft")))
    var configuration = Fixtures.configuration
    configuration.issuer = URL(string: "https://id.example.com/t/shop/")!
    let oathid = OathIDClient(
      configuration: configuration, store: MemoryStore(), transport: transport, logSink: NoLogSink())
    _ = try await oathid.start(.registration)
    #expect(transport.requests.first?.url?.absoluteString == "https://id.example.com/t/shop/v1/flows")
  }

  @Test func startWithoutAFlowTokenFails() async {
    let transport = MockTransport()
    transport.always("POST", "/v1/flows", .json(201, Fixtures.flow()))
    let oathid = OathIDClient(
      configuration: Fixtures.configuration, store: MemoryStore(), transport: transport, logSink: NoLogSink())
    await #expect(throws: ClientError.self) { try await oathid.start(.signIn) }
  }
}
