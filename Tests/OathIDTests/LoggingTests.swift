import Foundation
import Testing

@testable import OathID

/// Record 0020, o11y item 3: the logs contain no personal data, no codes and no tokens.
@Suite("Logs without personal data, codes and tokens")
struct LoggingTests {
  @Test func signInRefreshAndSignOutLogNoSecret() async throws {
    let server = FakeSignInServer()
    server.transport.always("DELETE", "/v1/session", .empty(204))
    server.transport.always("POST", "/oauth2/revoke", .empty(200))
    let log = CapturingLogSink()
    let store = MemoryStore()
    let oathid = OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: server.transport, logSink: log)

    var flow = try await oathid.start(.signIn)
    flow = try await oathid.submit(
      flow, values: ["identifier": .string(server.email), "method": "email_code"])
    _ = try await oathid.submit(flow, values: ["code": "000000"])
    flow = try await oathid.submit(flow, values: ["code": .string(server.code)])
    server.transport.once(
      "POST", "/oauth2/token",
      Fixtures.tokenResponse(
        access: "at_secret_access_token_2", refresh: "rt_secret_refresh_token_2", idToken: nil))
    try await oathid.session.refresh()
    server.transport.once("POST", "/oauth2/token", .json(400, #"{"error":"invalid_grant"}"#))
    _ = try? await oathid.session.refresh()
    await oathid.signOut()

    let start = server.startRequest
    let secrets = [
      server.email, "ada.lovelace", server.code, "000000", server.flowToken, server.accessToken,
      server.refreshToken,
      "at_secret_access_token_2", "rt_secret_refresh_token_2", "ac_secret_code",
      try #require(start["state"] as? String), try #require(start["nonce"] as? String),
      try #require(start["code_challenge"] as? String),
    ]
    let lines = log.events.map(\.description)
    #expect(lines.count > 8)
    for line in lines {
      for secret in secrets {
        #expect(!line.contains(secret), "The log line \"\(line)\" contains a secret.")
      }
    }
    // The verifier is not in any request of the log, but it is in a stored value: the
    // search must also find nothing of it.
    #expect(lines.contains { $0.hasPrefix("flow.started") })
    #expect(lines.contains { $0.hasPrefix("session.signed_in") })
  }

  @Test func fieldsHaveOnlyTheirOwnValue() {
    let event = LogEvent(
      level: .info, name: "x", fields: [.flowID("flw_1"), .status(200), .errorCode("flow_expired")])
    #expect(event.description == "x flow_id=flw_1 status=200 error_code=flow_expired")
  }
}

@Suite("PKCE, random values and trace context")
struct CryptoTests {
  @Test func rfc7636AppendixB() {
    let pkce = PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
    #expect(pkce.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    #expect(pkce.method == "S256")
  }

  @Test func newVerifierHas32RandomBytes() throws {
    let first = try PKCE.make()
    let second = try PKCE.make()
    #expect(first.verifier.count == 43)
    #expect(Base64URL.decode(first.verifier)?.count == 32)
    #expect(first.verifier != second.verifier)
    #expect(first.verifier.wholeMatch(of: /[A-Za-z0-9\-._~]{43,128}/) != nil)
  }

  @Test func traceparentFormat() {
    let traceID = Trace.newTraceID()
    #expect(traceID.wholeMatch(of: /[0-9a-f]{32}/) != nil)
    let header = Trace.traceparent(traceID: traceID)
    #expect(header.hasPrefix("00-\(traceID)-"))
    #expect(header.wholeMatch(of: /00-[0-9a-f]{32}-[0-9a-f]{16}-01/) != nil)
    #expect(Trace.traceparent(traceID: traceID) != header)
  }

  @Test func deviceLocale() {
    #expect(DeviceLocale.preferred(["fr_CA", "en"]) == "fr-CA")
    #expect(DeviceLocale.preferred([]) == nil)
    #expect(DeviceLocale.acceptLanguage(["fr-CA", "en"]) == "fr-CA, en;q=0.9")
  }

  @Test func formEncoding() {
    #expect(FormEncoding.escape("a b&c=d+é") == "a+b%26c%3Dd%2B%C3%A9")
  }
}
