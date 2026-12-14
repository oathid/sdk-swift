import Foundation
import Testing

@testable import OathID

@Suite("Step-up challenge (RFC 9470)")
struct StepUpTests {
  @Test func rfc9470Example() throws {
    let header =
      #"Bearer error="insufficient_user_authentication", error_description="A different authentication level is required", acr_values="myACR""#
    let challenge = try #require(StepUpChallenge.parse(header: header))
    #expect(challenge.acrValues == ["myACR"])
    #expect(challenge.maxAge == nil)
  }

  @Test func acrValuesAndMaxAge() throws {
    let header =
      #"Bearer error="insufficient_user_authentication", acr_values="urn:oathid:aal2 urn:oathid:aal1", max_age=5"#
    let challenge = try #require(StepUpChallenge.parse(header: header))
    #expect(challenge.acrValues == ["urn:oathid:aal2", "urn:oathid:aal1"])
    #expect(challenge.maxAge == 5)
  }

  @Test func secondChallenge() throws {
    let header =
      #"Basic realm="api", Bearer realm="api", error="insufficient_user_authentication", max_age="300""#
    let challenge = try #require(StepUpChallenge.parse(header: header))
    #expect(challenge.maxAge == 300)
  }

  @Test func otherErrorIsNoStepUp() {
    #expect(StepUpChallenge.parse(header: #"Bearer error="invalid_token""#) == nil)
    #expect(StepUpChallenge.parse(header: "Basic dXNlcjpwYXNz==") == nil)
    #expect(StepUpChallenge.parse(header: "") == nil)
  }

  @Test func quotedEscapes() throws {
    let header =
      #"Bearer error="insufficient_user_authentication", error_description="a \"quoted\" text", acr_values="x""#
    #expect(try #require(StepUpChallenge.parse(header: header)).acrValues == ["x"])
  }

  @Test func apiRequestGivesStepUpRequiredError() async throws {
    let transport = MockTransport()
    transport.always("GET", "/api/orders") { request in
      #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer at_1")
      return MockResponse(
        status: 401,
        headers: [
          "WWW-Authenticate":
            #"Bearer error="insufficient_user_authentication", acr_values="urn:oathid:aal2""#
        ])
    }
    let store = MemoryStore()
    let idToken = Fixtures.idToken(nonce: "n")
    let tokens = TokenSet(
      accessToken: "at_1", refreshToken: "rt_1", idToken: idToken, tokenType: "Bearer", scope: nil,
      expiresAt: Date().addingTimeInterval(600), claims: try IDTokenValidator.claims(of: idToken))
    try store.write(try JSONEncoder().encode(tokens), for: Fixtures.configuration.storeKey("tokens"))
    let oathid = OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: transport, logSink: NoLogSink())
    let request = URLRequest(url: URL(string: "https://api.example.com/api/orders")!)
    await #expect {
      try await oathid.session.send(request)
    } throws: { error in
      (error as? StepUpRequiredError)?.acrValues == ["urn:oathid:aal2"]
    }
    // No refresh for a step-up challenge.
    #expect(transport.requests("POST", "/oauth2/token").isEmpty)
  }

  @Test func stepUpStartsAFlowWithTheAccessToken() async throws {
    let transport = MockTransport()
    transport.always("POST", "/v1/flows", .json(201, Fixtures.flow(type: "step_up", flowToken: "ft")))
    let store = MemoryStore()
    let idToken = Fixtures.idToken(nonce: "n")
    let tokens = TokenSet(
      accessToken: "at_1", refreshToken: "rt_1", idToken: idToken, tokenType: "Bearer", scope: nil,
      expiresAt: Date().addingTimeInterval(600), claims: try IDTokenValidator.claims(of: idToken))
    try store.write(try JSONEncoder().encode(tokens), for: Fixtures.configuration.storeKey("tokens"))
    let oathid = OathIDClient(
      configuration: Fixtures.configuration, store: store, transport: transport, logSink: NoLogSink())
    _ = try await oathid.stepUp(
      for: StepUpRequiredError(traceID: nil, acrValues: ["urn:oathid:aal2"], maxAge: 60))
    let request = try #require(transport.requests("POST", "/v1/flows").first)
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer at_1")
    #expect(request.jsonBody["type"] as? String == "step_up")
    #expect(request.jsonBody["acr_values"] as? String == "urn:oathid:aal2")
    #expect(request.jsonBody["max_age"] as? Int == 60)
  }
}
