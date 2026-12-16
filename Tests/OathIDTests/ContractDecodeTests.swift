import Foundation
import Testing

@testable import OathID

/// The decode of the flow objects of `api/openapi/flow.yaml`. Each SDK ignores unknown
/// fields, node types, result types and enum values (API design, section 2).
@Suite("Contract: decode of the flow object")
struct ContractDecodeTests {
  private func decode(_ text: String) throws -> Flow {
    try JSONDecoder().decode(Flow.self, from: Data(text.utf8))
  }

  @Test func identifierStep() throws {
    let flow = try decode(Fixtures.flow(flowToken: "ft_1"))
    #expect(flow.id == "flw_01")
    #expect(flow.type == .signIn)
    #expect(flow.mode == .native)
    #expect(flow.state == .active)
    #expect(flow.locale == "en")
    #expect(flow.flowToken == "ft_1")
    let step = try #require(flow.step)
    #expect(step.name == "identifier")
    #expect(step.nodes.count == 3)
    guard case .input(let input) = step.nodes[0] else {
      Issue.record("The first node is not an input.")
      return
    }
    #expect(input.inputType == .email)
    #expect(input.required)
    #expect(input.label.key == "field.identifier")
    #expect(input.attributes["autocomplete"] == "username webauthn")
    guard case .passkey(let passkey) = step.nodes[1] else {
      Issue.record("The second node is not a passkey node.")
      return
    }
    #expect(passkey.ceremony == .get)
    #expect(passkey.mediation == .conditional)
    #expect(passkey.options["rpId"]?.stringValue == "login.example.com")
    guard case .button(let button) = step.nodes[2] else {
      Issue.record("The third node is not a button.")
      return
    }
    #expect(button.name == "method")
    #expect(button.value == "email_code")
    #expect(flow.result == nil)
  }

  @Test func jsonForBridgesHasNoSecrets() throws {
    let flow = try decode(Fixtures.flow(flowToken: "ft_secret", extra: #","csrf_token":"csrf_secret""#))
    let text = String(decoding: try flow.jsonData(), as: UTF8.self)
    #expect(!text.contains("ft_secret"))
    #expect(!text.contains("csrf_secret"))
    #expect(text.contains("flw_01"))
  }

  @Test func eachNodeTypeAndGroups() throws {
    let step = """
      {"name":"settings","nodes":[
        {"type":"input","name":"traits.name","group":"profile","input_type":"text","required":false,"value":"Ada",
         "label":{"key":"field.name","text":"Name"},"messages":[]},
        {"type":"text","name":"credential.crd_1","group":"passkey",
         "text":{"key":"info.credential","text":"Phone, added on 2026-12-01","type":"info",
                 "context":{"credential_id":"crd_1","name":"Phone","created_at":"2026-12-01T00:00:00Z"}}},
        {"type":"button","name":"remove_credential","group":"passkey","value":"crd_1",
         "label":{"key":"button.remove","text":"Remove"},"messages":[]},
        {"type":"passkey","name":"security_key","group":"security_key","ceremony":"create","mediation":"optional",
         "options":{"rp":{"id":"localhost","name":"OathID"},"user":{"id":"dXNlcg","name":"ada","displayName":"Ada"},
                    "challenge":"Y2g","pubKeyCredParams":[{"type":"public-key","alg":-7}]},
         "label":{"key":"button.security_key_create","text":"Add a security key"},"messages":[]},
        {"type":"image","name":"totp_qr","group":"totp","src":"data:image/png;base64,iVBORw0KGgo=","width":256,"height":256,
         "label":{"key":"image.totp_qr","text":"QR code"},"value":"JBSWY3DPEHPK3PXP",
         "value_label":{"key":"label.totp_secret","text":"Setup key"},"messages":[]},
        {"type":"text","name":"recovery_codes","group":"recovery_codes","values":["aaaa-bbbb-cccc-dddd"],
         "text":{"key":"info.recovery_codes","text":"Keep these codes.","type":"info"}}],
       "messages":[{"key":"success.profile_saved","text":"The profile is saved.","type":"success"}]}
      """
    let flow = try decode(Fixtures.flow(type: "settings", step: step))
    let nodes = try #require(flow.step?.nodes)
    #expect(nodes.map(\.type) == ["input", "text", "button", "passkey", "image", "text"])
    #expect(flow.step?.nodes(inGroup: "passkey").count == 2)
    #expect(flow.messages(ofType: .success).first?.key == "success.profile_saved")
    guard case .image(let image) = nodes[4] else {
      Issue.record("Not an image node.")
      return
    }
    #expect(image.value == "JBSWY3DPEHPK3PXP")
    #expect(image.valueLabel?.key == "label.totp_secret")
    #expect(image.imageData?.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
    guard case .text(let codes) = nodes[5] else {
      Issue.record("Not a text node.")
      return
    }
    #expect(codes.values == ["aaaa-bbbb-cccc-dddd"])
    guard case .passkey(let create) = nodes[3] else {
      Issue.record("Not a passkey node.")
      return
    }
    #expect(create.ceremony == .create)
    #expect(create.label?.key == "button.security_key_create")
  }

  @Test func messagesAndErrors() throws {
    let flow = try decode(Fixtures.flow(step: Fixtures.codeStepWithError))
    #expect(flow.hasErrors)
    #expect(flow.messages(ofType: .error).map(\.key) == ["error.code_invalid"])
    #expect(try decode(Fixtures.flow()).hasErrors == false)
  }

  @Test(arguments: [
    (#"{"type":"authorization_code","code":"c1","state":"s1"}"#, "authorization_code"),
    (#"{"type":"redirect","redirect_to":null}"#, "redirect"),
    (#"{"type":"redirect","redirect_to":"https://app.example.com/done"}"#, "redirect"),
    (#"{"type":"session","session_id":"ses_1","redirect_to":null}"#, "session"),
    (#"{"type":"signed_out","redirect_to":null}"#, "signed_out"),
    (#"{"type":"device_bound","proof":"x"}"#, "device_bound"),
  ])
  func eachResultType(result: String, type: String) throws {
    let flow = try decode(Fixtures.flow(state: "completed", step: "null", result: result))
    #expect(flow.step == nil)
    #expect(flow.result?.type == type)
  }

  @Test func authorizationCodeResult() throws {
    let flow = try decode(
      Fixtures.flow(
        state: "completed", step: "null", result: #"{"type":"authorization_code","code":"c1","state":null}"#))
    #expect(flow.result == .authorizationCode(code: "c1", state: nil))
  }

  @Test func unknownFieldsNodeTypesAndEnumValues() throws {
    let step = """
      {"name":"future_step","future_member":{"a":1},"nodes":[
        {"type":"slider","name":"level","min":1,"max":5,"group":"future","messages":[]},
        {"type":"input","name":"x","input_type":"color","required":false,"label":{"key":"k","text":"t"},"new":true},
        {"type":"passkey","name":"passkey","ceremony":"bind","mediation":"silent","options":{},"messages":[]}],
       "messages":[{"key":"k","text":"t","type":"warning"}]}
      """
    let flow = try decode(
      Fixtures.flow(
        type: "device_login", state: "paused", step: step, extra: #","future":[1,2,3],"policy":{"x":null}"#))
    #expect(flow.type.rawValue == "device_login")
    #expect(flow.state.rawValue == "paused")
    let nodes = try #require(flow.step?.nodes)
    guard case .unknown(let unknown) = nodes[0] else {
      Issue.record("An unknown node type is not kept as unknown.")
      return
    }
    #expect(unknown.type == "slider")
    #expect(unknown.name == "level")
    #expect(unknown.group == "future")
    #expect(unknown.json["max"]?.intValue == 5)
    guard case .input(let input) = nodes[1] else {
      Issue.record("Not an input.")
      return
    }
    #expect(input.inputType.rawValue == "color")
    guard case .passkey(let passkey) = nodes[2] else {
      Issue.record("Not a passkey node.")
      return
    }
    #expect(passkey.ceremony.rawValue == "bind")
    #expect(flow.step?.messages.first?.type.rawValue == "warning")
    #expect(flow.json["future"] == [1, 2, 3])
  }

  @Test func missingModeFails() {
    let text = Fixtures.flow().replacingOccurrences(of: #""mode":"native","#, with: "")
    #expect(!text.contains(#""mode""#))
    #expect(throws: DecodingError.self) { try decode(text) }
  }

  @Test func fractionalSeconds() throws {
    let text = Fixtures.flow().replacingOccurrences(
      of: "2099-12-14T10:15:00Z", with: "2099-12-14T10:15:00.123Z")
    #expect(try decode(text).expiresAt > Date())
  }

  @Test func missingRequiredFieldFails() {
    let text = Fixtures.flow().replacingOccurrences(of: #""id":"flw_01","#, with: "")
    #expect(throws: DecodingError.self) { try decode(text) }
  }

  @Test func problemDecode() throws {
    let text = """
      {"type":"https://docs.oathid.dev/errors/reauthentication_required","title":"T","status":403,
       "code":"reauthentication_required","trace_id":"4bf9","max_age":900,
       "errors":[{"pointer":"/traits/email","code":"identifier_taken"}],"future":"x"}
      """
    let problem = try JSONDecoder().decode(Problem.self, from: Data(text.utf8))
    #expect(problem.code == "reauthentication_required")
    #expect(problem.maxAge == 900)
    #expect(problem.traceID == "4bf9")
    #expect(problem.errors.first?.pointer == "/traits/email")
    #expect(problem.json["future"] == "x")
  }

  @Test func sessionDecode() throws {
    let text = """
      {"id":"ses_1","identity":{"id":"idn_1","traits":{"email":"a@example.com"},
       "identifiers":[{"type":"email","value":"a@example.com","verified":true}]},
       "authenticated_at":"2026-12-14T10:00:00Z","expires_at":"2026-12-15T10:00:00Z",
       "amr":["hwk","user"],"acr":"urn:oathid:aal2","csrf_token":"secret"}
      """
    let session = try JSONDecoder().decode(SessionInfo.self, from: Data(text.utf8))
    #expect(session.acr == "urn:oathid:aal2")
    #expect(session.identity.identifiers.first?.verified == true)
    #expect(session.json["csrf_token"] == nil)
  }

  @Test func sessionPageDecode() throws {
    let text = """
      {"data":[{"id":"ses_1","current":true,"authenticated_at":"2026-12-14T10:00:00Z",
       "created_at":"2026-12-14T10:00:00Z","expires_at":"2026-12-15T10:00:00Z","amr":["otp"],
       "acr":"urn:oathid:aal1","device":{"user_agent":null,"ip_address":"192.0.2.1"}}],"next_cursor":null}
      """
    let page = try JSONDecoder().decode(Page<SessionSummary>.self, from: Data(text.utf8))
    #expect(page.data.first?.current == true)
    #expect(page.data.first?.ipAddress == "192.0.2.1")
    #expect(page.nextCursor == nil)
  }

  @Test func jsonValueRoundTrip() throws {
    let value: JSONValue = ["a": 1, "b": [true, nil, "x", 1.5], "c": ["d": "e"]]
    let data = try JSONEncoder().encode(value)
    #expect(try JSONDecoder().decode(JSONValue.self, from: data) == value)
    #expect(try JSONDecoder().decode(JSONValue.self, from: Data("1".utf8)) == .number(1))
    #expect(try JSONDecoder().decode(JSONValue.self, from: Data("true".utf8)) == .bool(true))
  }
}
