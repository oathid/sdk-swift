import Foundation
import OathIDTesting
import Testing

@testable import OathID

/// A browser that answers with a callback URL that a function makes from the request.
struct ScriptedBrowser: WebAuthenticationSession {
  let answer: @Sendable (URLComponents) -> URL
  func authenticate(url: URL, callback: BrowserCallback, ephemeral: Bool) async throws -> URL {
    guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
      throw URLError(.badURL)
    }
    return answer(components)
  }
}

@Suite("Browser sign-in (RFC 8252)")
struct BrowserSignInTests {
  private func client(_ transport: MockTransport, redirect: String? = "dev.oathid.sample:/callback")
    -> OathIDClient
  {
    transport.always("GET", "/.well-known/openid-configuration", .json(200, Fixtures.discovery))
    var configuration = Fixtures.configuration
    configuration.redirectURI = redirect
    return OathIDClient(
      configuration: configuration, store: InMemorySecureStore(), transport: transport, logSink: NoLogSink())
  }

  private func value(_ components: URLComponents, _ name: String) -> String {
    components.queryItems?.first { $0.name == name }?.value ?? ""
  }

  @Test func signInSendsPKCEAndGetsTheTokens() async throws {
    let transport = MockTransport()
    let nonceBox = Box()
    transport.always("POST", "/oauth2/token") { request in
      let form = request.formBody
      #expect(form["grant_type"] == "authorization_code")
      #expect(form["code"] == "ac_1")
      #expect(form["redirect_uri"] == "dev.oathid.sample:/callback")
      #expect(PKCE.challenge(for: form["code_verifier"] ?? "") == nonceBox.challenge)
      return Fixtures.tokenResponse(
        access: "at_b", refresh: "rt_b", idToken: Fixtures.idToken(nonce: nonceBox.nonce))
    }
    let oathid = client(transport)
    let browser = ScriptedBrowser { components in
      #expect(components.path == "/oauth2/authorize")
      #expect(value(components, "response_type") == "code")
      #expect(value(components, "client_id") == "cli_app")
      #expect(value(components, "code_challenge_method") == "S256")
      #expect(value(components, "acr_values") == "urn:oathid:aal2")
      nonceBox.nonce = value(components, "nonce")
      nonceBox.challenge = value(components, "code_challenge")
      let state = value(components, "state")
      return URL(
        string: "dev.oathid.sample:/callback?code=ac_1&state=\(state)&iss=https%3A%2F%2Flogin.example.com")!
    }
    let credentials = try await oathid.signInWithBrowser(
      options: BrowserSignInOptions(acrValues: ["urn:oathid:aal2"]), session: browser)
    #expect(credentials.accessToken == "at_b")
    #expect(try await oathid.session.accessToken() == "at_b")
  }

  @Test func incorrectStateIsRefused() async throws {
    let transport = MockTransport()
    let oathid = client(transport)
    let browser = ScriptedBrowser { _ in URL(string: "dev.oathid.sample:/callback?code=ac_1&state=other")! }
    await #expect {
      try await oathid.signInWithBrowser(session: browser)
    } throws: { ($0 as? ClientError)?.reason == .stateMismatch }
    #expect(transport.requests("POST", "/oauth2/token").isEmpty)
    #expect(await oathid.session.isSignedIn == false)
  }

  @Test func otherIssuerIsRefused() async throws {
    let transport = MockTransport()
    let oathid = client(transport)
    let browser = ScriptedBrowser { components in
      URL(
        string:
          "dev.oathid.sample:/callback?code=ac_1&state=\(value(components, "state"))&iss=https%3A%2F%2Fevil.example"
      )!
    }
    await #expect {
      try await oathid.signInWithBrowser(session: browser)
    } throws: { ($0 as? ClientError)?.reason == .issuerMismatch }
    #expect(transport.requests("POST", "/oauth2/token").isEmpty)
  }

  @Test func oauthErrorOfTheCallback() async throws {
    let transport = MockTransport()
    let oathid = client(transport)
    let browser = ScriptedBrowser { components in
      URL(string: "dev.oathid.sample:/callback?error=access_denied&state=\(value(components, "state"))")!
    }
    await #expect {
      try await oathid.signInWithBrowser(session: browser)
    } throws: { ($0 as? ProblemError)?.code == "access_denied" }
  }

  @Test func withoutARedirectURI() async throws {
    let oathid = client(MockTransport(), redirect: nil)
    await #expect {
      try await oathid.signInWithBrowser(session: ScriptedBrowser { _ in URL(string: "x:/")! })
    } throws: { ($0 as? ClientError)?.reason == .invalidConfiguration }
  }

  @Test func httpsRedirectGivesAClaimedCallback() async throws {
    struct Recorder: WebAuthenticationSession {
      let box: Box
      func authenticate(url: URL, callback: BrowserCallback, ephemeral: Bool) async throws -> URL {
        box.callback = callback
        box.ephemeral = ephemeral
        throw ClientError(.browserCancelled)
      }
    }
    let box = Box()
    let oathid = client(MockTransport(), redirect: "https://app.example.com/oauth/callback")
    await #expect(throws: ClientError.self) {
      try await oathid.signInWithBrowser(
        options: BrowserSignInOptions(ephemeral: true), session: Recorder(box: box))
    }
    #expect(box.callback == .https(host: "app.example.com", path: "/oauth/callback"))
    #expect(box.ephemeral)
  }
}

final class Box: @unchecked Sendable {
  var nonce = ""
  var challenge = ""
  var callback: BrowserCallback?
  var ephemeral = false
}
