import AuthenticationServices
import Foundation

/// The passkey authenticator of the platform: AuthenticationServices with the platform
/// provider and the security key provider.
///
/// The app must have the associated domain `webcredentials:<relying party ID>`, and the
/// domain must serve the file `apple-app-site-association` with the app ID.
///
/// A node with the mediation `conditional` gives an AutoFill request: the call waits
/// until the person selects a passkey in the AutoFill of the identifier field. A new
/// ceremony cancels it, and the waiting call then throws ``PasskeyError`` with
/// ``PasskeyError/Code/cancelled``.
public struct PlatformPasskeyAuthenticator: PasskeyAuthenticator {
  private let anchor: @MainActor @Sendable () -> ASPresentationAnchor

  /// - Parameter anchor: The window that shows the system sheet of the ceremony.
  public init(anchor: @escaping @MainActor @Sendable () -> ASPresentationAnchor) {
    self.anchor = anchor
  }

  public func create(_ request: PasskeyCreationRequest) async throws -> JSONValue {
    try await MainActor.run { try Self.ensureAvailable() }
    let anchor = self.anchor
    return try await Ceremony.run(anchor: anchor, autoFill: false) {
      [Self.registrationRequest(request)]
    }
  }

  public func get(_ request: PasskeyAssertionRequest) async throws -> JSONValue {
    try await MainActor.run { try Self.ensureAvailable() }
    let anchor = self.anchor
    let autoFill = request.mediation == .conditional
    return try await Ceremony.run(anchor: anchor, autoFill: autoFill) {
      Self.assertionRequests(request, autoFill: autoFill)
    }
  }

  @MainActor
  private static func ensureAvailable() throws {
    #if os(iOS)
      guard #available(iOS 16.0, *) else { throw PasskeyError(.unsupported) }
    #endif
  }

  @MainActor
  private static func registrationRequest(_ request: PasskeyCreationRequest) -> ASAuthorizationRequest {
    switch request.kind {
    case .securityKey:
      let provider = ASAuthorizationSecurityKeyPublicKeyCredentialProvider(
        relyingPartyIdentifier: request.relyingPartyID)
      let registration = provider.createCredentialRegistrationRequest(
        challenge: request.challenge, displayName: request.userDisplayName, name: request.userName,
        userID: request.userID)
      registration.credentialParameters = request.algorithms.map {
        ASAuthorizationPublicKeyCredentialParameters(algorithm: ASCOSEAlgorithmIdentifier(rawValue: $0))
      }
      registration.residentKeyPreference = residentKey(request.residentKey)
      registration.userVerificationPreference = userVerification(request.userVerification)
      registration.attestationPreference = attestation(request.attestation)
      if #available(iOS 17.4, macOS 14.4, *) {
        registration.excludedCredentials = request.excludeCredentials.map {
          ASAuthorizationSecurityKeyPublicKeyCredentialDescriptor(
            credentialID: $0.id,
            transports: ASAuthorizationSecurityKeyPublicKeyCredentialDescriptor.Transport.allSupported)
        }
      }
      return registration
    case .platform:
      let provider = ASAuthorizationPlatformPublicKeyCredentialProvider(
        relyingPartyIdentifier: request.relyingPartyID)
      let registration = provider.createCredentialRegistrationRequest(
        challenge: request.challenge, name: request.userName, userID: request.userID)
      registration.userVerificationPreference = userVerification(request.userVerification)
      registration.attestationPreference = attestation(request.attestation)
      if #available(iOS 17.4, macOS 14.4, *) {
        registration.excludedCredentials = request.excludeCredentials.map {
          ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0.id)
        }
      }
      return registration
    }
  }

  @MainActor
  private static func assertionRequests(_ request: PasskeyAssertionRequest, autoFill: Bool)
    -> [ASAuthorizationRequest]
  {
    let platform = ASAuthorizationPlatformPublicKeyCredentialProvider(
      relyingPartyIdentifier: request.relyingPartyID
    )
    .createCredentialAssertionRequest(challenge: request.challenge)
    platform.allowedCredentials = request.allowCredentials.map {
      ASAuthorizationPlatformPublicKeyCredentialDescriptor(credentialID: $0.id)
    }
    platform.userVerificationPreference = userVerification(request.userVerification)
    // The AutoFill of the identifier field accepts the platform request only.
    if autoFill { return [platform] }
    let securityKey = ASAuthorizationSecurityKeyPublicKeyCredentialProvider(
      relyingPartyIdentifier: request.relyingPartyID
    )
    .createCredentialAssertionRequest(challenge: request.challenge)
    securityKey.allowedCredentials = request.allowCredentials.map {
      ASAuthorizationSecurityKeyPublicKeyCredentialDescriptor(
        credentialID: $0.id,
        transports: ASAuthorizationSecurityKeyPublicKeyCredentialDescriptor.Transport.allSupported)
    }
    securityKey.userVerificationPreference = userVerification(request.userVerification)
    return [platform, securityKey]
  }

  private static func userVerification(_ value: String)
    -> ASAuthorizationPublicKeyCredentialUserVerificationPreference
  {
    switch value {
    case "required": .required
    case "discouraged": .discouraged
    default: .preferred
    }
  }

  private static func residentKey(_ value: String) -> ASAuthorizationPublicKeyCredentialResidentKeyPreference
  {
    switch value {
    case "required": .required
    case "discouraged": .discouraged
    default: .preferred
    }
  }

  private static func attestation(_ value: String) -> ASAuthorizationPublicKeyCredentialAttestationKind {
    switch value {
    case "direct": .direct
    case "indirect": .indirect
    case "enterprise": .enterprise
    default: .none
    }
  }
}

/// One ceremony of `ASAuthorizationController`, with a continuation for the result.
@MainActor
private final class Ceremony: NSObject, ASAuthorizationControllerDelegate,
  ASAuthorizationControllerPresentationContextProviding
{
  private var continuation: CheckedContinuation<JSONValue, any Error>?
  private let anchor: @MainActor @Sendable () -> ASPresentationAnchor
  private var controller: ASAuthorizationController?
  // The controller does not keep its delegate. The ceremony keeps itself until the end.
  private var keepAlive: Ceremony?

  private init(anchor: @escaping @MainActor @Sendable () -> ASPresentationAnchor) {
    self.anchor = anchor
  }

  static func run(
    anchor: @escaping @MainActor @Sendable () -> ASPresentationAnchor, autoFill: Bool,
    requests: @escaping @MainActor () -> [ASAuthorizationRequest]
  ) async throws -> JSONValue {
    try await withCheckedThrowingContinuation { continuation in
      Task { @MainActor in
        let ceremony = Ceremony(anchor: anchor)
        ceremony.continuation = continuation
        ceremony.keepAlive = ceremony
        let controller = ASAuthorizationController(authorizationRequests: requests())
        controller.delegate = ceremony
        controller.presentationContextProvider = ceremony
        ceremony.controller = controller
        if autoFill {
          #if os(iOS)
            controller.performAutoFillAssistedRequests()
          #else
            controller.performRequests()
          #endif
        } else {
          controller.performRequests()
        }
      }
    }
  }

  nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
    MainActor.assumeIsolated { anchor() }
  }

  nonisolated func authorizationController(
    controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization
  ) {
    let credential = authorization.credential
    MainActor.assumeIsolated {
      finish(Result { try Self.json(credential) })
    }
  }

  nonisolated func authorizationController(
    controller: ASAuthorizationController, didCompleteWithError error: any Error
  ) {
    let code = (error as? ASAuthorizationError)?.code
    MainActor.assumeIsolated {
      finish(.failure(PasskeyError(Self.reason(code))))
    }
  }

  private func finish(_ result: Result<JSONValue, any Error>) {
    continuation?.resume(with: result)
    continuation = nil
    controller = nil
    keepAlive = nil
  }

  private static func reason(_ code: ASAuthorizationError.Code?) -> PasskeyError.Code {
    guard let code else { return .failed }
    if #available(iOS 18.0, macOS 15.0, *), code == .matchedExcludedCredential {
      return .exists
    }
    switch code {
    case .canceled: return .cancelled
    case .notHandled, .notInteractive: return .unsupported
    default: return .failed
    }
  }

  private static func json(_ credential: any ASAuthorizationCredential) throws -> JSONValue {
    switch credential {
    case let registration as ASAuthorizationPlatformPublicKeyCredentialRegistration:
      guard let attestation = registration.rawAttestationObject else { throw PasskeyError(.failed) }
      var attachment: String? = "platform"
      if #available(iOS 16.6, macOS 13.5, *) {
        attachment = registration.attachment == .crossPlatform ? "cross-platform" : "platform"
      }
      return PasskeyCredentialJSON.registration(
        credentialID: registration.credentialID, clientDataJSON: registration.rawClientDataJSON,
        attestationObject: attestation,
        transports: attachment == "platform" ? ["internal", "hybrid"] : ["hybrid"],
        attachment: attachment)
    case let registration as ASAuthorizationSecurityKeyPublicKeyCredentialRegistration:
      guard let attestation = registration.rawAttestationObject else { throw PasskeyError(.failed) }
      var transports: [String] = []
      if #available(iOS 17.5, macOS 14.5, *) {
        transports = registration.transports.map(\.rawValue)
      }
      return PasskeyCredentialJSON.registration(
        credentialID: registration.credentialID, clientDataJSON: registration.rawClientDataJSON,
        attestationObject: attestation, transports: transports, attachment: "cross-platform")
    case let assertion as ASAuthorizationPlatformPublicKeyCredentialAssertion:
      var attachment: String? = "platform"
      if #available(iOS 16.6, macOS 13.5, *) {
        attachment = assertion.attachment == .crossPlatform ? "cross-platform" : "platform"
      }
      return PasskeyCredentialJSON.assertion(
        credentialID: assertion.credentialID, clientDataJSON: assertion.rawClientDataJSON,
        authenticatorData: assertion.rawAuthenticatorData, signature: assertion.signature,
        userHandle: assertion.userID, attachment: attachment)
    case let assertion as ASAuthorizationSecurityKeyPublicKeyCredentialAssertion:
      return PasskeyCredentialJSON.assertion(
        credentialID: assertion.credentialID, clientDataJSON: assertion.rawClientDataJSON,
        authenticatorData: assertion.rawAuthenticatorData, signature: assertion.signature,
        userHandle: assertion.userID, attachment: "cross-platform")
    default:
      throw PasskeyError(.failed)
    }
  }
}
