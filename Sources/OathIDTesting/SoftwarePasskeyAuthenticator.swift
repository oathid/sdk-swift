import CryptoKit
import Foundation
import OathID

/// A passkey authenticator in software for tests (SDK plan, decision D-9). It makes P-256
/// credentials (ES256) with the attestation `none`, and signs the assertions with them.
///
/// The client data has the origin `https://<relying party ID>`, as the platform
/// authenticator of iOS gives it. The server must accept that origin: add it to the
/// tenant setting `webauthn.origins`.
///
/// Do not use this authenticator in an app for persons. It keeps the keys in the memory
/// of the process.
public actor SoftwarePasskeyAuthenticator: PasskeyAuthenticator {
  /// A credential of the authenticator.
  public struct Credential: Sendable {
    public let id: Data
    public let relyingPartyID: String
    public let userHandle: Data
    public let userName: String
    let key: P256.Signing.PrivateKey
    var signCount: UInt32

    /// The public key of the credential.
    public var publicKey: P256.Signing.PublicKey { key.publicKey }
  }

  private var credentials: [Credential] = []
  private let origin: (@Sendable (String) -> String)
  /// True if the authenticator sets the flag "user verified".
  public let userVerification: Bool

  /// - Parameters:
  ///   - userVerification: Set the flag "user verified" (UV). The server gives the level
  ///     `urn:oathid:aal2` only for a passkey with user verification.
  ///   - origin: The origin of the client data for a relying party ID. The default is
  ///     `https://<relying party ID>`.
  public init(userVerification: Bool = true, origin: (@Sendable (String) -> String)? = nil) {
    self.userVerification = userVerification
    self.origin = origin ?? { "https://\($0)" }
  }

  /// The credentials that the authenticator made.
  public var allCredentials: [Credential] { credentials }

  public func create(_ request: PasskeyCreationRequest) async throws -> JSONValue {
    guard request.algorithms.contains(-7) else { throw PasskeyError(.unsupported) }
    let excluded = Set(request.excludeCredentials.map(\.id))
    if credentials.contains(where: { excluded.contains($0.id) }) {
      throw PasskeyError(.exists)
    }
    let key = P256.Signing.PrivateKey()
    let id = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
    let clientData = clientDataJSON(
      type: "webauthn.create", challenge: request.challenge, rpID: request.relyingPartyID)
    let publicKey = key.publicKey.x963Representation
    let coseKey = CBOR.encode(
      .map([
        (.int(1), .int(2)),
        (.int(3), .int(-7)),
        (.int(-1), .int(1)),
        (.int(-2), .bytes(publicKey.subdata(in: 1..<33))),
        (.int(-3), .bytes(publicKey.subdata(in: 33..<65))),
      ]))
    var authenticatorData = rpIDHash(request.relyingPartyID)
    authenticatorData.append(flags(attested: true))
    authenticatorData.append(contentsOf: [0, 0, 0, 0])
    authenticatorData.append(Data(count: 16))
    authenticatorData.append(contentsOf: [UInt8(id.count >> 8), UInt8(id.count & 0xff)])
    authenticatorData.append(id)
    authenticatorData.append(coseKey)
    let attestationObject = CBOR.encode(
      .map([
        (.text("fmt"), .text("none")),
        (.text("attStmt"), .map([])),
        (.text("authData"), .bytes(authenticatorData)),
      ]))
    credentials.append(
      Credential(
        id: id, relyingPartyID: request.relyingPartyID, userHandle: request.userID,
        userName: request.userName,
        key: key, signCount: 0))
    return PasskeyCredentialJSON.registration(
      credentialID: id, clientDataJSON: clientData, attestationObject: attestationObject,
      transports: ["internal", "hybrid"], attachment: "platform")
  }

  public func get(_ request: PasskeyAssertionRequest) async throws -> JSONValue {
    let allowed = Set(request.allowCredentials.map(\.id))
    guard
      let index = credentials.lastIndex(where: {
        $0.relyingPartyID == request.relyingPartyID && (allowed.isEmpty || allowed.contains($0.id))
      })
    else {
      throw PasskeyError(.cancelled)
    }
    credentials[index].signCount += 1
    let credential = credentials[index]
    let clientData = clientDataJSON(
      type: "webauthn.get", challenge: request.challenge, rpID: request.relyingPartyID)
    var authenticatorData = rpIDHash(request.relyingPartyID)
    authenticatorData.append(flags(attested: false))
    let count = credential.signCount
    authenticatorData.append(contentsOf: [24, 16, 8, 0].map { UInt8((count >> $0) & 0xff) })
    var signed = authenticatorData
    signed.append(Data(SHA256.hash(data: clientData)))
    let signature = try credential.key.signature(for: signed).derRepresentation
    return PasskeyCredentialJSON.assertion(
      credentialID: credential.id, clientDataJSON: clientData, authenticatorData: authenticatorData,
      signature: signature, userHandle: credential.userHandle, attachment: "platform")
  }

  private func clientDataJSON(type: String, challenge: Data, rpID: String) -> Data {
    let object: [String: Any] = [
      "type": type,
      "challenge": Base64URL.encode(challenge),
      "origin": origin(rpID),
      "crossOrigin": false,
    ]
    // The keys are sorted, thus the bytes do not change between runs.
    return
      (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]))
      ?? Data()
  }

  private func rpIDHash(_ rpID: String) -> Data {
    Data(SHA256.hash(data: Data(rpID.utf8)))
  }

  /// UP (user present) always, UV (user verified) if set, AT for a registration.
  private func flags(attested: Bool) -> UInt8 {
    var value: UInt8 = 0x01
    if userVerification { value |= 0x04 }
    if attested { value |= 0x40 }
    return value
  }
}
