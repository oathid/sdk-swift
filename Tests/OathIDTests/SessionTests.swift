import Foundation
import Testing

@testable import OathID

@Suite("Session: tokens, refresh and sign-out")
struct SessionTests {
  private let tokensKey = Fixtures.configuration.storeKey("tokens")

  /// A store with the tokens of a session. The access token expires in `expiresIn`
  /// seconds.
  private func signedInStore(expiresIn: TimeInterval, refresh: String? = "rt_1", access: String = "at_1")
    throws
    -> MemoryStore
  {
    let store = MemoryStore()
    let idToken = Fixtures.idToken(nonce: "n1")
    let tokens = TokenSet(
      accessToken: access, refreshToken: refresh, idToken: idToken, tokenType: "Bearer",
      scope: "openid offline_access",
      expiresAt: Date().addingTimeInterval(expiresIn), claims: try IDTokenValidator.claims(of: idToken))
    try store.write(try JSONEncoder().encode(tokens), for: tokensKey)
    return store
  }

  private func client(_ transport: MockTransport, _ store: MemoryStore, log: any LogSink = NoLogSink())
    -> OathIDClient
  {
    transport.always("GET", "/.well-known/openid-configuration", .json(200, Fixtures.discovery))
    return OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: transport, logSink: log)
  }

  @Test func validTokenNeedsNoRefresh() async throws {
    let transport = MockTransport()
    let oathid = client(transport, try signedInStore(expiresIn: 600))
    #expect(try await oathid.session.accessToken() == "at_1")
    #expect(transport.requests("POST", "/oauth2/token").isEmpty)
  }

  @Test func parallelCallsSendOneRefresh() async throws {
    let transport = MockTransport()
    transport.always("POST", "/oauth2/token") { request in
      #expect(request.formBody["grant_type"] == "refresh_token")
      #expect(request.formBody["refresh_token"] == "rt_1")
      try await Task.sleep(for: .milliseconds(100))
      return Fixtures.tokenResponse(access: "at_2", refresh: "rt_2", idToken: nil)
    }
    let oathid = client(transport, try signedInStore(expiresIn: -10))
    let tokens = try await withThrowingTaskGroup(of: String.self) { group in
      for _ in 0..<20 {
        group.addTask { try await oathid.session.accessToken() }
      }
      var all: [String] = []
      for try await token in group { all.append(token) }
      return all
    }
    #expect(tokens.count == 20)
    #expect(Set(tokens) == ["at_2"])
    #expect(transport.requests("POST", "/oauth2/token").count == 1)
  }

  @Test func storeHasTheNewRefreshTokenBeforeTheAppGetsTheAccessToken() async throws {
    let transport = MockTransport()
    transport.always(
      "POST", "/oauth2/token", Fixtures.tokenResponse(access: "at_2", refresh: "rt_2", idToken: nil))
    let store = try signedInStore(expiresIn: -10)
    let oathid = client(transport, store)
    let token = try await oathid.session.accessToken()
    store.record("app got \(token)")
    let operations = store.operations
    let write = try #require(operations.lastIndex(of: "write \(tokensKey)"))
    let app = try #require(operations.firstIndex(of: "app got at_2"))
    #expect(write < app)
    let stored = try JSONDecoder().decode(TokenSet.self, from: try #require(try store.read(tokensKey)))
    #expect(stored.refreshToken == "rt_2")
    #expect(stored.accessToken == "at_2")
  }

  @Test func failedStoreWriteGivesNoAccessToken() async throws {
    let transport = MockTransport()
    transport.always(
      "POST", "/oauth2/token", Fixtures.tokenResponse(access: "at_2", refresh: "rt_2", idToken: nil))
    let store = try signedInStore(expiresIn: -10)
    store.failWrites = true
    let oathid = client(transport, store)
    await #expect {
      try await oathid.session.accessToken()
    } throws: { error in
      (error as? ClientError)?.reason == .storeFailed
    }
  }

  @Test func refreshKeepsTheRefreshTokenIfTheResponseHasNone() async throws {
    let transport = MockTransport()
    transport.always(
      "POST", "/oauth2/token", Fixtures.tokenResponse(access: "at_2", refresh: nil, idToken: nil))
    let store = try signedInStore(expiresIn: -10)
    _ = try await client(transport, store).session.refresh()
    let stored = try JSONDecoder().decode(TokenSet.self, from: try #require(try store.read(tokensKey)))
    #expect(stored.refreshToken == "rt_1")
  }

  @Test func invalidGrantEndsTheSession() async throws {
    let transport = MockTransport()
    transport.always(
      "POST", "/oauth2/token", .json(400, #"{"error":"invalid_grant","error_description":"x"}"#))
    let store = try signedInStore(expiresIn: -10)
    let oathid = client(transport, store)
    await #expect {
      try await oathid.session.accessToken()
    } throws: { error in
      (error as? SessionEndedError)?.cause == "invalid_grant"
    }
    #expect(try store.read(tokensKey) == nil)
    #expect(await oathid.session.isSignedIn == false)
  }

  @Test func networkErrorKeepsTheSession() async throws {
    let transport = MockTransport()
    transport.always("POST", "/oauth2/token") { _ in throw URLError(.timedOut) }
    let store = try signedInStore(expiresIn: -10)
    let oathid = client(transport, store)
    await #expect(throws: NetworkError.self) { try await oathid.session.accessToken() }
    #expect(try store.read(tokensKey) != nil)
  }

  @Test func withoutARefreshTokenTheSessionEnds() async throws {
    let transport = MockTransport()
    let store = try signedInStore(expiresIn: -10, refresh: nil)
    let oathid = client(transport, store)
    await #expect(throws: SessionEndedError.self) { try await oathid.session.accessToken() }
    #expect(transport.requests("POST", "/oauth2/token").isEmpty)
  }

  @Test func unauthenticatedGivesOneRefreshAndOneMoreRequest() async throws {
    let transport = MockTransport()
    transport.once("GET", "/v1/session", .problem(401, code: "unauthenticated"))
    transport.once("GET", "/v1/session") { request in
      #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer at_2")
      return .json(
        200, #"{"id":"ses_1","identity":{"id":"idn_1","traits":{},"identifiers":[]},"amr":[],"acr":"a"}"#)
    }
    transport.always(
      "POST", "/oauth2/token", Fixtures.tokenResponse(access: "at_2", refresh: "rt_2", idToken: nil))
    let oathid = client(transport, try signedInStore(expiresIn: 600))
    let info = try await oathid.session.info()
    #expect(info.id == "ses_1")
    #expect(transport.requests("POST", "/oauth2/token").count == 1)
    #expect(transport.requests("GET", "/v1/session").count == 2)
  }

  @Test func unauthenticatedAfterTheRefreshEndsTheSession() async throws {
    let transport = MockTransport()
    transport.always("GET", "/v1/session", .problem(401, code: "unauthenticated"))
    transport.always(
      "POST", "/oauth2/token", Fixtures.tokenResponse(access: "at_2", refresh: "rt_2", idToken: nil))
    let store = try signedInStore(expiresIn: 600)
    let oathid = client(transport, store)
    await #expect(throws: SessionEndedError.self) { try await oathid.session.info() }
    #expect(transport.requests("GET", "/v1/session").count == 2)
    #expect(try store.read(tokensKey) == nil)
  }

  @Test func signOutRemovesTheTokensAndRevokesTheRefreshToken() async throws {
    let transport = MockTransport()
    transport.always("DELETE", "/v1/session", .empty(204))
    transport.always("POST", "/oauth2/revoke", .empty(200))
    let store = try signedInStore(expiresIn: 600)
    let oathid = client(transport, store)
    let outcome = await oathid.signOut()
    #expect(outcome == .complete)
    #expect(store.keys.isEmpty)
    let delete = try #require(transport.requests("DELETE", "/v1/session").first)
    #expect(delete.value(forHTTPHeaderField: "Authorization") == "Bearer at_1")
    let revoke = try #require(transport.requests("POST", "/oauth2/revoke").first).formBody
    #expect(revoke["token"] == "rt_1")
    #expect(revoke["token_type_hint"] == "refresh_token")
    #expect(revoke["client_id"] == "cli_app")
  }

  @Test func signOutWithoutANetworkRemovesTheTokens() async throws {
    let transport = MockTransport()
    transport.always("DELETE", "/v1/session") { _ in throw URLError(.notConnectedToInternet) }
    transport.always("POST", "/oauth2/revoke") { _ in throw URLError(.notConnectedToInternet) }
    let store = try signedInStore(expiresIn: 600)
    let oathid = client(transport, store)
    let outcome = await oathid.signOut()
    #expect(outcome == .localOnly(code: "network_error"))
    #expect(store.keys.isEmpty)
    #expect(await oathid.session.isSignedIn == false)
  }

  @Test func revokeTheCurrentSessionRemovesTheTokens() async throws {
    let transport = MockTransport()
    transport.always("DELETE", "/v1/sessions/ses_01", .empty(204))
    let store = try signedInStore(expiresIn: 600)
    let oathid = client(transport, store)
    try await oathid.session.revokeSession("ses_01")
    #expect(store.keys.isEmpty)
  }

  @Test func revokeAnotherSessionKeepsTheTokens() async throws {
    let transport = MockTransport()
    transport.always("DELETE", "/v1/sessions/ses_99", .empty(204))
    let store = try signedInStore(expiresIn: 600)
    try await client(transport, store).session.revokeSession("ses_99")
    #expect(try store.read(tokensKey) != nil)
  }

  @Test func listSessions() async throws {
    let transport = MockTransport()
    transport.always("GET", "/v1/sessions") { request in
      #expect(request.url?.query == "cursor=c1&limit=10")
      return .json(200, #"{"data":[],"next_cursor":"c2"}"#)
    }
    let page = try await client(transport, try signedInStore(expiresIn: 600)).session.sessions(
      cursor: "c1", limit: 10)
    #expect(page.nextCursor == "c2")
  }

  @Test func exportNeedsARecentSignIn() async throws {
    let transport = MockTransport()
    transport.always(
      "GET", "/v1/session/export", .problem(403, code: "reauthentication_required", extra: #","max_age":900"#)
    )
    let oathid = client(transport, try signedInStore(expiresIn: 600))
    await #expect {
      try await oathid.session.exportData()
    } throws: { error in
      (error as? ReauthenticationRequiredError)?.maxAge == 900
    }
  }

  @Test func exportGivesTheData() async throws {
    let transport = MockTransport()
    transport.always("GET", "/v1/session/export", .json(200, #"{"exported_at":"2026-12-14T10:00:00Z"}"#))
    let data = try await client(transport, try signedInStore(expiresIn: 600)).session.exportData()
    #expect(String(decoding: data, as: UTF8.self).contains("exported_at"))
  }
}

@Suite("ID token checks (OIDC Core 1.0, section 3.1.3.7)")
struct IDTokenTests {
  private func validate(_ token: String, nonce: String? = "n1") throws -> IDTokenClaims {
    try IDTokenValidator.validate(
      token, issuer: Fixtures.issuer, clientID: Fixtures.clientID, nonce: nonce, clockSkew: 120)
  }

  @Test func validToken() throws {
    let claims = try validate(Fixtures.idToken(nonce: "n1"))
    #expect(claims.subject == "idn_01")
    #expect(claims.sessionID == "ses_01")
    #expect(claims.amr == ["otp"])
  }

  @Test func otherIssuer() {
    #expect { try validate(Fixtures.idToken(nonce: "n1", issuer: "https://evil.example.com")) } throws: {
      ($0 as? ClientError)?.reason == .issuerMismatch
    }
  }

  @Test func otherAudience() {
    #expect { try validate(Fixtures.idToken(nonce: "n1", audience: "cli_other")) } throws: {
      ($0 as? ClientError)?.reason == .invalidIDToken
    }
  }

  @Test func audienceList() throws {
    #expect(try validate(Fixtures.idToken(nonce: "n1", audience: ["cli_app", "api"])).audience.count == 2)
  }

  @Test func expiredToken() {
    #expect { try validate(Fixtures.idToken(nonce: "n1", expiresIn: -600)) } throws: {
      ($0 as? ClientError)?.reason == .invalidIDToken
    }
  }

  @Test func otherNonce() {
    #expect { try validate(Fixtures.idToken(nonce: "n2")) } throws: {
      ($0 as? ClientError)?.reason == .nonceMismatch
    }
  }

  @Test func missingNonce() {
    #expect { try validate(Fixtures.idToken(nonce: nil)) } throws: {
      ($0 as? ClientError)?.reason == .nonceMismatch
    }
  }

  @Test func notAJWT() {
    #expect { try validate("abc") } throws: { ($0 as? ClientError)?.reason == .invalidIDToken }
  }

  @Test func codeExchangeRefusesAnIncorrectNonce() async throws {
    let server = FakeSignInServer()
    server.transport.once(
      "POST", "/oauth2/token",
      Fixtures.tokenResponse(access: "at", refresh: "rt", idToken: Fixtures.idToken(nonce: "other")))
    let store = MemoryStore()
    let oathid = OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: server.transport, logSink: NoLogSink())
    var flow = try await oathid.start(.signIn)
    flow = try await oathid.submit(
      flow, values: ["identifier": .string(server.email), "method": "email_code"])
    await #expect {
      try await oathid.submit(flow, values: ["code": .string(server.code)])
    } throws: { ($0 as? ClientError)?.reason == .nonceMismatch }
    #expect(store.keys.isEmpty)
  }

  @Test func discoveryWithAnotherIssuerFails() async throws {
    let server = FakeSignInServer()
    server.transport.always(
      "GET", "/.well-known/openid-configuration",
      .json(
        200,
        Fixtures.discovery.replacingOccurrences(
          of: #""issuer":"https://login.example.com""#, with: #""issuer":"https://evil.example.com""#)))
    let oathid = OathIDClient(
      configuration: Fixtures.configuration, store: MemoryStore(), transport: server.transport,
      logSink: NoLogSink())
    var flow = try await oathid.start(.signIn)
    flow = try await oathid.submit(
      flow, values: ["identifier": .string(server.email), "method": "email_code"])
    await #expect {
      try await oathid.submit(flow, values: ["code": .string(server.code)])
    } throws: { ($0 as? ClientError)?.reason == .issuerMismatch }
    #expect(server.transport.requests("POST", "/oauth2/token").isEmpty)
  }
}
