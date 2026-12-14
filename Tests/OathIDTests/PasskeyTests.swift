import CryptoKit
import Foundation
import OathIDTesting
import Testing

@testable import OathID

@Suite("Passkeys: options, JSON forms and the software authenticator")
struct PasskeyTests {
  private func node(_ json: String) throws -> PasskeyNode {
    try JSONDecoder().decode(PasskeyNode.self, from: Data(json.utf8))
  }

  private let createNode = """
    {"type":"passkey","name":"passkey","ceremony":"create","mediation":"optional",
     "options":{"rp":{"id":"localhost","name":"OathID Dev"},
                "user":{"id":"dXNlci0x","name":"ada@example.com","displayName":"Ada"},
                "challenge":"Y2hhbGxlbmdlLTE","pubKeyCredParams":[{"type":"public-key","alg":-7},{"type":"public-key","alg":-257}],
                "timeout":60000,"excludeCredentials":[{"type":"public-key","id":"AQID","transports":["internal"]}],
                "authenticatorSelection":{"residentKey":"required","userVerification":"preferred"}},
     "messages":[]}
    """

  private let getNode = """
    {"type":"passkey","name":"passkey","ceremony":"get","mediation":"conditional",
     "options":{"challenge":"Y2hhbGxlbmdlLTI","rpId":"localhost","userVerification":"preferred","allowCredentials":[]},
     "messages":[]}
    """

  @Test func creationOptions() throws {
    let request = try PasskeyCreationRequest(node: try node(createNode))
    #expect(request.kind == .platform)
    #expect(request.relyingPartyID == "localhost")
    #expect(request.userID == Data("user-1".utf8))
    #expect(request.userName == "ada@example.com")
    #expect(request.userDisplayName == "Ada")
    #expect(request.challenge == Data("challenge-1".utf8))
    #expect(request.algorithms == [-7, -257])
    #expect(request.excludeCredentials.first?.id == Data([1, 2, 3]))
    #expect(request.residentKey == "required")
    #expect(request.timeout == 60000)
  }

  @Test func securityKeyNode() throws {
    let text = createNode.replacingOccurrences(of: #""name":"passkey""#, with: #""name":"security_key""#)
    #expect(try PasskeyCreationRequest(node: try node(text)).kind == .securityKey)
  }

  @Test func assertionOptions() throws {
    let request = try PasskeyAssertionRequest(node: try node(getNode))
    #expect(request.relyingPartyID == "localhost")
    #expect(request.challenge == Data("challenge-2".utf8))
    #expect(request.allowCredentials.isEmpty)
    #expect(request.mediation == .conditional)
  }

  @Test func incorrectOptions() throws {
    let noChallenge = getNode.replacingOccurrences(of: #""challenge":"Y2hhbGxlbmdlLTI","#, with: "")
    #expect { try PasskeyAssertionRequest(node: try node(noChallenge)) } throws: {
      ($0 as? PasskeyError)?.reason == .invalidOptions
    }
    let badUser = createNode.replacingOccurrences(of: "dXNlci0x", with: "+/+/")
    #expect { try PasskeyCreationRequest(node: try node(badUser)) } throws: {
      ($0 as? PasskeyError)?.reason == .invalidOptions
    }
    #expect { try PasskeyCreationRequest(node: try node(getNode)) } throws: {
      ($0 as? PasskeyError)?.reason == .invalidOptions
    }
  }

  @Test func softwareRegistrationHasTheWebAuthnForm() async throws {
    let authenticator = SoftwarePasskeyAuthenticator()
    let json = try await authenticator.create(try PasskeyCreationRequest(node: try node(createNode)))
    #expect(json["type"] == "public-key")
    #expect(json["id"] == json["rawId"])
    #expect(json["authenticatorAttachment"] == "platform")
    let response = try #require(json["response"])
    let clientData = try #require(response["clientDataJSON"]?.stringValue.flatMap(Base64URL.decode))
    let client = try #require(try JSONSerialization.jsonObject(with: clientData) as? [String: Any])
    #expect(client["type"] as? String == "webauthn.create")
    #expect(client["challenge"] as? String == "Y2hhbGxlbmdlLTE")
    #expect(client["origin"] as? String == "https://localhost")
    let attestation = try #require(response["attestationObject"]?.stringValue.flatMap(Base64URL.decode))
    // A CBOR map with 3 items: "fmt" = "none", "attStmt" = {}, "authData".
    #expect(attestation.first == 0xA3)
    #expect(attestation.range(of: Data("none".utf8)) != nil)
    let authData = try #require(authenticatorData(in: attestation))
    #expect(authData.prefix(32) == Data(SHA256.hash(data: Data("localhost".utf8))))
    #expect(authData[32] == 0x45)  // UP, UV and AT
  }

  @Test func softwareAssertionHasAValidSignature() async throws {
    let authenticator = SoftwarePasskeyAuthenticator()
    _ = try await authenticator.create(try PasskeyCreationRequest(node: try node(createNode)))
    let json = try await authenticator.get(try PasskeyAssertionRequest(node: try node(getNode)))
    let response = try #require(json["response"])
    let clientData = try #require(response["clientDataJSON"]?.stringValue.flatMap(Base64URL.decode))
    let authData = try #require(response["authenticatorData"]?.stringValue.flatMap(Base64URL.decode))
    let signature = try #require(response["signature"]?.stringValue.flatMap(Base64URL.decode))
    #expect(response["userHandle"] == "dXNlci0x")
    #expect(authData.count == 37)
    #expect(authData[32] == 0x05)  // UP and UV
    #expect(authData.suffix(4) == Data([0, 0, 0, 1]))
    let credential = try #require(await authenticator.allCredentials.first)
    var signed = authData
    signed.append(Data(SHA256.hash(data: clientData)))
    let publicKey = credential.publicKey
    #expect(
      publicKey.isValidSignature(try P256.Signing.ECDSASignature(derRepresentation: signature), for: signed))
  }

  @Test func softwareAuthenticatorRefusesAnExcludedCredential() async throws {
    let authenticator = SoftwarePasskeyAuthenticator()
    let first = try await authenticator.create(try PasskeyCreationRequest(node: try node(createNode)))
    let id = try #require(first["id"]?.stringValue)
    let again = createNode.replacingOccurrences(of: #""id":"AQID""#, with: #""id":"\#(id)""#)
    await #expect {
      try await authenticator.create(try PasskeyCreationRequest(node: try node(again)))
    } throws: { ($0 as? PasskeyError)?.reason == .exists }
  }

  @Test func softwareAuthenticatorWithoutACredential() async throws {
    await #expect {
      try await SoftwarePasskeyAuthenticator().get(try PasskeyAssertionRequest(node: try node(getNode)))
    } throws: { ($0 as? PasskeyError)?.reason == .cancelled }
  }

  @Test func submitPasskeySendsTheCredentialAsTheNodeValue() async throws {
    let step = """
      {"name":"passkey_enroll","nodes":[\(createNode),
        {"type":"button","name":"action","value":"skip","label":{"key":"button.skip","text":"Skip"}}],"messages":[]}
      """
    let transport = MockTransport()
    transport.always("POST", "/v1/flows", .json(201, Fixtures.flow(step: step, flowToken: "ft")))
    transport.always("POST", "/v1/flows/flw_01/submit", .json(200, Fixtures.flow(step: Fixtures.codeStep)))
    let oathid = OathIDClient(
      configuration: Fixtures.configuration, store: InMemorySecureStore(), transport: transport,
      logSink: NoLogSink())
    let flow = try await oathid.start(.signIn)
    guard case .passkey(let passkey) = try #require(flow.step?.node(named: "passkey")) else {
      Issue.record("No passkey node.")
      return
    }
    _ = try await oathid.submitPasskey(flow, node: passkey, authenticator: SoftwarePasskeyAuthenticator())
    let body = try #require(transport.requests("POST", "/v1/flows/flw_01/submit").first).jsonBody
    #expect(body["step"] as? String == "passkey_enroll")
    let value = try #require((body["values"] as? [String: Any])?["passkey"] as? [String: Any])
    #expect(value["type"] as? String == "public-key")
    #expect((value["response"] as? [String: Any])?["attestationObject"] is String)
  }

  @Test func cancelledCeremonySendsNothing() async throws {
    struct Cancelling: PasskeyAuthenticator {
      func create(_ request: PasskeyCreationRequest) async throws -> JSONValue {
        throw PasskeyError(.cancelled)
      }
      func get(_ request: PasskeyAssertionRequest) async throws -> JSONValue {
        throw PasskeyError(.cancelled)
      }
    }
    let transport = MockTransport()
    transport.always("POST", "/v1/flows", .json(201, Fixtures.flow(flowToken: "ft")))
    let oathid = OathIDClient(
      configuration: Fixtures.configuration, store: InMemorySecureStore(), transport: transport,
      logSink: NoLogSink())
    let flow = try await oathid.start(.signIn)
    guard case .passkey(let passkey) = try #require(flow.step?.node(named: "passkey")) else {
      Issue.record("No passkey node.")
      return
    }
    await #expect {
      try await oathid.submitPasskey(flow, node: passkey, authenticator: Cancelling())
    } throws: { ($0 as? PasskeyError)?.code == "passkey_cancelled" }
    #expect(transport.requests("POST", "/v1/flows/flw_01/submit").isEmpty)
  }

  /// The bytes of "authData" in the attestation object: a CBOR byte string after the key.
  private func authenticatorData(in attestation: Data) -> Data? {
    guard let key = attestation.range(of: Data([0x68]) + Data("authData".utf8)) else { return nil }
    var index = key.upperBound
    let head = attestation[index]
    index += 1
    var length = Int(head & 0x1f)
    if length == 24 {
      length = Int(attestation[index])
      index += 1
    } else if length == 25 {
      length = Int(attestation[index]) << 8 | Int(attestation[index + 1])
      index += 2
    }
    return attestation.subdata(in: index..<(index + length))
  }
}
