import Foundation

/// A passkey authenticator: the platform authenticator of AuthenticationServices, or the
/// software authenticator of the package `OathIDTesting` in tests.
///
/// Each function returns the JSON form of the `PublicKeyCredential` of WebAuthn Level 3
/// (`PublicKeyCredential.toJSON()`), with base64url values. The SDK sends it as the
/// value of the `passkey` node.
public protocol PasskeyAuthenticator: Sendable {
  /// Makes a credential: the ceremony `create`.
  func create(_ request: PasskeyCreationRequest) async throws -> JSONValue
  /// Uses a credential: the ceremony `get`.
  func get(_ request: PasskeyAssertionRequest) async throws -> JSONValue
}

/// The kind of authenticator that a `create` ceremony asks for.
public enum PasskeyKind: Sendable, Hashable {
  /// A passkey of the platform, synced by the platform (the node `passkey`).
  case platform
  /// A security key (the node `security_key`).
  case securityKey
}

/// A credential descriptor of the options.
public struct PasskeyCredentialDescriptor: Sendable, Hashable {
  public let id: Data
  /// The transports, for example `usb`, `nfc`, `ble`, `internal` or `hybrid`.
  public let transports: [String]
}

/// The options of a `create` ceremony: `PublicKeyCredentialCreationOptions` of WebAuthn
/// Level 3 in its JSON form.
public struct PasskeyCreationRequest: Sendable, Hashable {
  public let kind: PasskeyKind
  public let relyingPartyID: String
  public let relyingPartyName: String
  public let userID: Data
  public let userName: String
  public let userDisplayName: String
  public let challenge: Data
  /// The COSE algorithms, in the sequence of preference. `-7` is ES256.
  public let algorithms: [Int]
  /// The credentials that the authenticator must not have.
  public let excludeCredentials: [PasskeyCredentialDescriptor]
  /// `required`, `preferred` or `discouraged`.
  public let userVerification: String
  /// `required`, `preferred` or `discouraged`.
  public let residentKey: String
  /// `none`, `indirect`, `direct` or `enterprise`.
  public let attestation: String
  /// The timeout in milliseconds, if the options give one.
  public let timeout: Int?

  /// The options of a `passkey` node with the ceremony `create`.
  ///
  /// - Throws: ``PasskeyError`` with ``PasskeyError/Code/invalidOptions`` if a required
  ///   member is missing or is not base64url.
  public init(node: PasskeyNode) throws {
    guard node.ceremony == .create else { throw PasskeyError(.invalidOptions) }
    let options = node.options
    guard let rp = options["rp"], let user = options["user"],
      let challenge = options["challenge"]?.stringValue.flatMap(Base64URL.decode),
      let userIDText = user["id"]?.stringValue, let userID = Base64URL.decode(userIDText),
      let userName = user["name"]?.stringValue
    else {
      throw PasskeyError(.invalidOptions)
    }
    let rpID = rp["id"]?.stringValue ?? ""
    guard !rpID.isEmpty, !challenge.isEmpty, !userID.isEmpty else { throw PasskeyError(.invalidOptions) }
    kind = node.name == "security_key" ? .securityKey : .platform
    relyingPartyID = rpID
    relyingPartyName = rp["name"]?.stringValue ?? rpID
    self.userID = userID
    self.userName = userName
    userDisplayName = user["displayName"]?.stringValue ?? userName
    self.challenge = challenge
    let parameters = options["pubKeyCredParams"]?.arrayValue ?? []
    let algorithms = parameters.compactMap { $0["alg"]?.intValue }
    self.algorithms = algorithms.isEmpty ? [-7] : algorithms
    excludeCredentials = try PasskeyCredentialDescriptor.list(options["excludeCredentials"])
    let selection = options["authenticatorSelection"]
    userVerification = selection?["userVerification"]?.stringValue ?? "preferred"
    residentKey =
      selection?["residentKey"]?.stringValue
      ?? (selection?["requireResidentKey"]?.boolValue == true ? "required" : "discouraged")
    attestation = options["attestation"]?.stringValue ?? "none"
    timeout = options["timeout"]?.intValue
  }
}

/// The options of a `get` ceremony: `PublicKeyCredentialRequestOptions` of WebAuthn
/// Level 3 in its JSON form.
public struct PasskeyAssertionRequest: Sendable, Hashable {
  public let relyingPartyID: String
  public let challenge: Data
  /// The permitted credentials. Empty: each discoverable credential of the relying party.
  public let allowCredentials: [PasskeyCredentialDescriptor]
  /// `required`, `preferred` or `discouraged`.
  public let userVerification: String
  /// The mediation of the node. `conditional` is the AutoFill of the identifier field.
  public let mediation: PasskeyMediation
  public let timeout: Int?

  /// The options of a `passkey` node with the ceremony `get`.
  ///
  /// - Throws: ``PasskeyError`` with ``PasskeyError/Code/invalidOptions`` if a required
  ///   member is missing or is not base64url.
  public init(node: PasskeyNode) throws {
    guard node.ceremony == .get else { throw PasskeyError(.invalidOptions) }
    let options = node.options
    guard let challenge = options["challenge"]?.stringValue.flatMap(Base64URL.decode), !challenge.isEmpty,
      let rpID = options["rpId"]?.stringValue, !rpID.isEmpty
    else {
      throw PasskeyError(.invalidOptions)
    }
    relyingPartyID = rpID
    self.challenge = challenge
    allowCredentials = try PasskeyCredentialDescriptor.list(options["allowCredentials"])
    userVerification = options["userVerification"]?.stringValue ?? "preferred"
    mediation = node.mediation
    timeout = options["timeout"]?.intValue
  }
}

extension PasskeyCredentialDescriptor {
  static func list(_ value: JSONValue?) throws -> [PasskeyCredentialDescriptor] {
    guard let items = value?.arrayValue else { return [] }
    return try items.map { item in
      guard let text = item["id"]?.stringValue, let id = Base64URL.decode(text) else {
        throw PasskeyError(.invalidOptions)
      }
      let transports = item["transports"]?.arrayValue?.compactMap(\.stringValue) ?? []
      return PasskeyCredentialDescriptor(id: id, transports: transports)
    }
  }
}

/// The JSON forms of a `PublicKeyCredential` (WebAuthn Level 3, `toJSON()`).
public enum PasskeyCredentialJSON {
  /// The JSON of a registration.
  public static func registration(
    credentialID: Data, clientDataJSON: Data, attestationObject: Data, transports: [String],
    attachment: String?
  ) -> JSONValue {
    var object: [String: JSONValue] = [
      "id": .string(Base64URL.encode(credentialID)),
      "rawId": .string(Base64URL.encode(credentialID)),
      "type": "public-key",
      "response": .object([
        "clientDataJSON": .string(Base64URL.encode(clientDataJSON)),
        "attestationObject": .string(Base64URL.encode(attestationObject)),
        "transports": .array(transports.map(JSONValue.string)),
      ]),
      "clientExtensionResults": .object([:]),
    ]
    if let attachment {
      object["authenticatorAttachment"] = .string(attachment)
    }
    return .object(object)
  }

  /// The JSON of an assertion.
  public static func assertion(
    credentialID: Data, clientDataJSON: Data, authenticatorData: Data, signature: Data, userHandle: Data?,
    attachment: String?
  ) -> JSONValue {
    var response: [String: JSONValue] = [
      "clientDataJSON": .string(Base64URL.encode(clientDataJSON)),
      "authenticatorData": .string(Base64URL.encode(authenticatorData)),
      "signature": .string(Base64URL.encode(signature)),
    ]
    if let userHandle {
      response["userHandle"] = .string(Base64URL.encode(userHandle))
    }
    var object: [String: JSONValue] = [
      "id": .string(Base64URL.encode(credentialID)),
      "rawId": .string(Base64URL.encode(credentialID)),
      "type": "public-key",
      "response": .object(response),
      "clientExtensionResults": .object([:]),
    ]
    if let attachment {
      object["authenticatorAttachment"] = .string(attachment)
    }
    return .object(object)
  }
}
