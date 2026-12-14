import Foundation
import Testing

@testable import OathID

/// The `settings` and `step_up` flows belong to the session: each request sends the
/// access token.
@Suite("Flows of a session")
struct SessionFlowTests {
  private func signedIn(_ transport: MockTransport) throws -> (OathIDClient, MemoryStore) {
    transport.always("GET", "/.well-known/openid-configuration", .json(200, Fixtures.discovery))
    let store = MemoryStore()
    let idToken = Fixtures.idToken(nonce: "n")
    let tokens = TokenSet(
      accessToken: "at_1", refreshToken: "rt_1", idToken: idToken, tokenType: "Bearer", scope: nil,
      expiresAt: Date().addingTimeInterval(600), claims: try IDTokenValidator.claims(of: idToken))
    try store.write(try JSONEncoder().encode(tokens), for: Fixtures.configuration.storeKey("tokens"))
    let client = OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: transport, logSink: NoLogSink())
    return (client, store)
  }

  @Test func eachRequestOfASettingsFlowSendsTheAccessToken() async throws {
    let transport = MockTransport()
    transport.always(
      "POST", "/v1/flows",
      .json(201, Fixtures.flow(type: "settings", step: Fixtures.codeStep, flowToken: "ft")))
    transport.always(
      "POST", "/v1/flows/flw_01/submit", .json(200, Fixtures.flow(type: "settings", step: Fixtures.codeStep)))
    transport.always(
      "GET", "/v1/flows/flw_01", .json(200, Fixtures.flow(type: "settings", step: Fixtures.codeStep)))
    transport.always("DELETE", "/v1/flows/flw_01", .empty(204))
    let (oathid, store) = try signedIn(transport)
    let flow = try await oathid.start(.settings)
    _ = try await oathid.submit(flow, values: ["action": "add_totp"])
    _ = try await oathid.reload(flow)
    let restarted = OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: transport, logSink: NoLogSink())
    _ = try await restarted.resume(.settings)
    try await oathid.cancel(flow)
    let flowRequests = transport.requests.filter { $0.url?.path.hasPrefix("/v1/flows") == true }
    #expect(flowRequests.count == 5)
    for request in flowRequests {
      #expect(
        request.value(forHTTPHeaderField: "Authorization") == "Bearer at_1",
        "\(request.httpMethod ?? "") \(request.url?.path ?? "")")
    }
    #expect(
      flowRequests.dropFirst().allSatisfy { $0.value(forHTTPHeaderField: "X-OathID-Flow-Token") == "ft" })
  }

  @Test func unauthenticatedSubmitGivesOneRefreshAndOneMoreSubmit() async throws {
    let transport = MockTransport()
    transport.always(
      "POST", "/v1/flows",
      .json(201, Fixtures.flow(type: "settings", step: Fixtures.codeStep, flowToken: "ft")))
    transport.once("POST", "/v1/flows/flw_01/submit", .problem(401, code: "unauthenticated"))
    transport.once("POST", "/v1/flows/flw_01/submit") { request in
      #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer at_2")
      return .json(200, Fixtures.flow(type: "settings", step: Fixtures.codeStep))
    }
    transport.always(
      "POST", "/oauth2/token", Fixtures.tokenResponse(access: "at_2", refresh: "rt_2", idToken: nil))
    let (oathid, _) = try signedIn(transport)
    let flow = try await oathid.start(.settings)
    let next = try await oathid.submit(flow, values: ["action": "add_totp"])
    #expect(next.step?.name == "code")
    #expect(transport.requests("POST", "/oauth2/token").count == 1)
    #expect(transport.requests("POST", "/v1/flows/flw_01/submit").count == 2)
  }

  @Test func signInFlowSendsNoAccessToken() async throws {
    let transport = MockTransport()
    transport.always("POST", "/v1/flows", .json(201, Fixtures.flow(flowToken: "ft")))
    transport.always("POST", "/v1/flows/flw_01/submit", .json(200, Fixtures.flow(step: Fixtures.codeStep)))
    let (oathid, _) = try signedIn(transport)
    let flow = try await oathid.start(.signIn)
    _ = try await oathid.submit(flow, values: ["identifier": "a@example.com"])
    #expect(transport.requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil })
  }

  @Test func resumeWithoutAFlowNeedsNoSession() async throws {
    let oathid = OathIDClient(
      configuration: Fixtures.configuration, store: MemoryStore(), transport: MockTransport(),
      logSink: NoLogSink())
    #expect(try await oathid.resume(.settings) == nil)
  }
}

@Suite("Flows of an ended session")
struct EndedSessionFlowTests {
  @Test func resumeOfASettingsFlowAfterTheEndOfTheSessionRemovesItsState() async throws {
    let transport = MockTransport()
    transport.always("GET", "/.well-known/openid-configuration", .json(200, Fixtures.discovery))
    transport.always("POST", "/oauth2/token", .json(400, #"{"error":"invalid_grant"}"#))
    let store = MemoryStore()
    let context = FlowContext(
      flowID: "flw_01", flowType: "settings", flowToken: "ft", codeVerifier: "v", state: "s", nonce: "n",
      redirectURI: nil, expiresAt: Date().addingTimeInterval(600), traceID: "t")
    try store.write(try JSONEncoder().encode(context), for: Fixtures.configuration.storeKey("flow.settings"))
    let idToken = Fixtures.idToken(nonce: "n")
    let tokens = TokenSet(
      accessToken: "at_1", refreshToken: "rt_1", idToken: idToken, tokenType: "Bearer", scope: nil,
      expiresAt: Date().addingTimeInterval(-10), claims: try IDTokenValidator.claims(of: idToken))
    try store.write(try JSONEncoder().encode(tokens), for: Fixtures.configuration.storeKey("tokens"))
    let oathid = OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: transport, logSink: NoLogSink())
    await #expect(throws: SessionEndedError.self) { try await oathid.resume(.settings) }
    #expect(store.keys.isEmpty)
    #expect(try await oathid.resume(.settings) == nil)
  }
}
