import Foundation
import Testing

@testable import OathID

@Suite("Regressions of the review of pull request 8")
struct ReviewRegressionTests {
  @Test func resumeDoesNotSendAUsedCodeAgain() async throws {
    let server = FakeSignInServer()
    // The token request does not get a response: the app stops during the request.
    server.transport.once("POST", "/oauth2/token") { _ in throw URLError(.networkConnectionLost) }
    let store = MemoryStore()
    let first = OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: server.transport, logSink: NoLogSink())
    var flow = try await first.start(.signIn)
    flow = try await first.submit(
      flow, values: ["identifier": .string(server.email), "method": "email_code"])
    server.transport.once("POST", "/v1/flows/flw_01/submit") { request in
      let state = server.startRequest["state"] as? String ?? ""
      return .json(
        200,
        Fixtures.flow(
          state: "completed", step: "null",
          result: #"{"type":"authorization_code","code":"ac_secret_code","state":"\#(state)"}"#))
    }
    await #expect(throws: NetworkError.self) {
      try await first.submit(flow, values: ["code": .string(server.code)])
    }
    #expect(server.transport.requests("POST", "/oauth2/token").count == 1)
    // The server keeps the completed flow.
    server.transport.always("GET", "/v1/flows/flw_01") { _ in
      let state = server.startRequest["state"] as? String ?? ""
      return .json(
        200,
        Fixtures.flow(
          state: "completed", step: "null",
          result: #"{"type":"authorization_code","code":"ac_secret_code","state":"\#(state)"}"#))
    }
    let restarted = OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: server.transport, logSink: NoLogSink())
    _ = try await restarted.resume(.signIn)
    #expect(server.transport.requests("POST", "/oauth2/token").count == 1)
  }

  @Test func resumeOfAFlowThatTheServerDoesNotHaveGivesNil() async throws {
    let server = FakeSignInServer()
    let store = MemoryStore()
    _ = try await OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: server.transport, logSink: NoLogSink()
    )
    .start(.signIn)
    server.transport.once("GET", "/v1/flows/flw_01", .problem(404, code: "not_found"))
    let restarted = OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: server.transport, logSink: NoLogSink())
    #expect(try await restarted.resume(.signIn) == nil)
    #expect(store.keys.isEmpty)
  }

  @Test func signOutDuringARefreshKeepsTheStoreEmpty() async throws {
    let transport = MockTransport()
    transport.always("GET", "/.well-known/openid-configuration", .json(200, Fixtures.discovery))
    transport.always("POST", "/oauth2/token") { _ in
      try await Task.sleep(for: .milliseconds(300))
      return Fixtures.tokenResponse(access: "at_2", refresh: "rt_2", idToken: nil)
    }
    transport.always("DELETE", "/v1/session", .empty(204))
    transport.always("POST", "/oauth2/revoke", .empty(200))
    let store = MemoryStore()
    let idToken = Fixtures.idToken(nonce: "n")
    let tokens = TokenSet(
      accessToken: "at_1", refreshToken: "rt_1", idToken: idToken, tokenType: "Bearer", scope: nil,
      expiresAt: Date().addingTimeInterval(-10), claims: try IDTokenValidator.claims(of: idToken))
    try store.write(try JSONEncoder().encode(tokens), for: Fixtures.configuration.storeKey("tokens"))
    let oathid = OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: transport, logSink: NoLogSink())
    let refresh = Task { try await oathid.session.accessToken() }
    try await Task.sleep(for: .milliseconds(50))
    await oathid.signOut()
    await #expect(throws: SessionEndedError.self) { try await refresh.value }
    #expect(store.keys.isEmpty)
    #expect(await oathid.session.isSignedIn == false)
  }

  @Test func transportRefusesRedirects() async throws {
    let delegate = NoRedirects()
    let session = URLSession(configuration: .ephemeral)
    let task = session.dataTask(with: URL(string: "https://example.com")!)
    let response = HTTPURLResponse(
      url: URL(string: "https://example.com")!, statusCode: 307, httpVersion: nil, headerFields: nil)!
    let next = await delegate.urlSession(
      session, task: task, willPerformHTTPRedirection: response,
      newRequest: URLRequest(url: URL(string: "https://other.example")!))
    #expect(next == nil)
  }
}
