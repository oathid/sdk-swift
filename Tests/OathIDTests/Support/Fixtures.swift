import Foundation
import Testing

@testable import OathID

enum Fixtures {
  static let issuer = "https://login.example.com"
  static let clientID = "cli_app"

  static var configuration: OathIDConfiguration {
    OathIDConfiguration(
      issuer: URL(string: issuer)!, clientID: clientID, scopes: ["openid", "offline_access"])
  }

  static let discovery = """
    {"issuer":"https://login.example.com",
     "authorization_endpoint":"https://login.example.com/oauth2/authorize",
     "token_endpoint":"https://login.example.com/oauth2/token",
     "revocation_endpoint":"https://login.example.com/oauth2/revoke",
     "end_session_endpoint":"https://login.example.com/oauth2/end_session"}
    """

  static let identifierStep = """
    {"name":"identifier","nodes":[
      {"type":"input","name":"identifier","input_type":"email","required":true,
       "label":{"key":"field.identifier","text":"Email address"},
       "attributes":{"autocomplete":"username webauthn"},"messages":[]},
      {"type":"passkey","name":"passkey","ceremony":"get","mediation":"conditional",
       "options":{"challenge":"Y2hhbGxlbmdl","rpId":"login.example.com"},"messages":[]},
      {"type":"button","name":"method","value":"email_code",
       "label":{"key":"button.email_code","text":"Email me a code"},"messages":[]}],
     "messages":[]}
    """

  static let codeStep = """
    {"name":"code","nodes":[
      {"type":"text","name":"code_sent","text":{"key":"info.code_sent","text":"We sent a code to a...@example.com.","type":"info","context":{"address":"a...@example.com"}}},
      {"type":"input","name":"code","input_type":"code","required":true,
       "label":{"key":"field.code","text":"Code"},"attributes":{"autocomplete":"one-time-code","maxlength":"6"},"messages":[]},
      {"type":"button","name":"action","value":"submit","label":{"key":"button.continue","text":"Continue"}},
      {"type":"button","name":"action","value":"resend","label":{"key":"button.resend","text":"Send a new code"}}],
     "messages":[]}
    """

  static let codeStepWithError = """
    {"name":"code","nodes":[
      {"type":"input","name":"code","input_type":"code","required":true,
       "label":{"key":"field.code","text":"Code"},
       "messages":[{"key":"error.code_invalid","text":"The code is not correct.","type":"error"}]}],
     "messages":[]}
    """

  /// A flow object. `step` and `result` are JSON texts or `null`.
  static func flow(
    id: String = "flw_01", type: String = "sign_in", state: String = "active", step: String = identifierStep,
    result: String = "null", flowToken: String? = nil, extra: String = ""
  ) -> String {
    let token = flowToken.map { #","flow_token":"\#($0)""# } ?? ""
    return """
      {"id":"\(id)","type":"\(type)","mode":"native","state":"\(state)","client_id":"cli_app",
       "return_to":null,"locale":"en","issued_at":"2026-12-14T10:00:00Z",
       "expires_at":"2099-12-14T10:15:00Z","step":\(step),"result":\(result)\(token)\(extra)}
      """
  }

  /// An unsigned JWT with the claims. The SDK does not examine the signature.
  static func jwt(_ claims: [String: Any]) -> String {
    let header = Base64URL.encode(Data(#"{"alg":"RS256","typ":"JWT"}"#.utf8))
    let payload = Base64URL.encode(
      try! JSONSerialization.data(withJSONObject: claims, options: [.sortedKeys]))
    return "\(header).\(payload).c2lnbmF0dXJl"
  }

  static func idToken(
    nonce: String?, issuer: String = issuer, audience: Any = clientID, expiresIn: TimeInterval = 900,
    subject: String = "idn_01", acr: String = "urn:oathid:aal1", sid: String = "ses_01"
  ) -> String {
    var claims: [String: Any] = [
      "iss": issuer, "sub": subject, "aud": audience, "azp": clientID,
      "exp": Int(Date().timeIntervalSince1970 + expiresIn), "iat": Int(Date().timeIntervalSince1970),
      "auth_time": Int(Date().timeIntervalSince1970), "acr": acr, "amr": ["otp"], "sid": sid,
    ]
    if let nonce { claims["nonce"] = nonce }
    return jwt(claims)
  }

  static func tokenResponse(
    access: String, refresh: String?, idToken: String?, expiresIn: Int = 900,
    scope: String = "openid offline_access"
  ) -> MockResponse {
    var object: [String: Any] = [
      "access_token": access, "token_type": "Bearer", "expires_in": expiresIn, "scope": scope,
    ]
    if let refresh { object["refresh_token"] = refresh }
    if let idToken { object["id_token"] = idToken }
    let data = try! JSONSerialization.data(withJSONObject: object)
    return MockResponse(status: 200, headers: ["Content-Type": "application/json"], body: data)
  }
}

/// A server for one email-code sign-in: start, identifier, code, token request.
final class FakeSignInServer: @unchecked Sendable {
  let transport = MockTransport()
  private let lock = NSLock()
  private var startBody: [String: Any] = [:]
  let flowToken = "ft_secret_flow_token_123"
  let email = "ada.lovelace@example.com"
  let code = "424242"
  let accessToken = "at_secret_access_token_1"
  let refreshToken = "rt_secret_refresh_token_1"

  var startRequest: [String: Any] { lock.withLock { startBody } }

  init() {
    transport.always("GET", "/.well-known/openid-configuration", .json(200, Fixtures.discovery))
    transport.always("POST", "/v1/flows") { [self] request in
      lock.withLock { startBody = request.jsonBody }
      return .json(201, Fixtures.flow(flowToken: flowToken))
    }
    transport.always("GET", "/v1/flows/flw_01") { [self] request in
      guard request.value(forHTTPHeaderField: "X-OathID-Flow-Token") == flowToken else {
        return .problem(403, code: "flow_token_invalid")
      }
      return .json(200, Fixtures.flow(step: Fixtures.codeStep))
    }
    transport.always("POST", "/v1/flows/flw_01/submit") { [self] request in
      guard request.value(forHTTPHeaderField: "X-OathID-Flow-Token") == flowToken else {
        return .problem(403, code: "flow_token_invalid")
      }
      let body = request.jsonBody
      let values = body["values"] as? [String: Any] ?? [:]
      if body["step"] as? String == "identifier" {
        return .json(200, Fixtures.flow(step: Fixtures.codeStep))
      }
      if values["code"] as? String == code {
        let state = lock.withLock { startBody["state"] as? String ?? "" }
        return .json(
          200,
          Fixtures.flow(
            state: "completed", step: "null",
            result: #"{"type":"authorization_code","code":"ac_secret_code","state":"\#(state)"}"#))
      }
      return .json(400, Fixtures.flow(step: Fixtures.codeStepWithError))
    }
    transport.always("POST", "/oauth2/token") { [self] request in
      let form = request.formBody
      let verifier = form["code_verifier"] ?? ""
      let challenge = lock.withLock { startBody["code_challenge"] as? String }
      guard form["grant_type"] == "authorization_code", form["code"] == "ac_secret_code",
        PKCE.challenge(for: verifier) == challenge
      else {
        return .json(400, #"{"error":"invalid_grant"}"#)
      }
      let nonce = lock.withLock { startBody["nonce"] as? String }
      return Fixtures.tokenResponse(
        access: accessToken, refresh: refreshToken, idToken: Fixtures.idToken(nonce: nonce))
    }
  }
}
