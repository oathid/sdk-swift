import Foundation

/// The tokens of the session that the SDK keeps in the secure store.
struct TokenSet: Codable, Sendable, Equatable {
  let accessToken: String
  let refreshToken: String?
  let idToken: String?
  let tokenType: String
  let scope: String?
  let expiresAt: Date
  let claims: IDTokenClaims?
}

/// The response of the token endpoint (RFC 6749, section 5.1).
struct TokenResponse: Decodable {
  let accessToken: String
  let tokenType: String?
  let expiresIn: Double?
  let refreshToken: String?
  let idToken: String?
  let scope: String?

  enum CodingKeys: String, CodingKey {
    case scope
    case accessToken = "access_token"
    case tokenType = "token_type"
    case expiresIn = "expires_in"
    case refreshToken = "refresh_token"
    case idToken = "id_token"
  }
}

/// The claims of the ID token that the SDK reads.
public struct IDTokenClaims: Codable, Sendable, Hashable {
  public let issuer: String
  /// The identity ID (prefix `idn_`).
  public let subject: String
  public let audience: [String]
  public let expiresAt: Date
  public let issuedAt: Date?
  public let authTime: Date?
  public let nonce: String?
  /// The authentication level, for example `urn:oathid:aal2`.
  public let acr: String?
  /// The authentication methods (RFC 8176).
  public let amr: [String]
  /// The session ID (prefix `ses_`).
  public let sessionID: String?
  public let authorizedParty: String?

  enum CodingKeys: String, CodingKey {
    case nonce, acr, amr
    case issuer = "iss"
    case subject = "sub"
    case audience = "aud"
    case expiresAt = "exp"
    case issuedAt = "iat"
    case authTime = "auth_time"
    case sessionID = "sid"
    case authorizedParty = "azp"
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    issuer = try container.decode(String.self, forKey: .issuer)
    subject = try container.decode(String.self, forKey: .subject)
    if let single = try? container.decode(String.self, forKey: .audience) {
      audience = [single]
    } else {
      audience = try container.decode([String].self, forKey: .audience)
    }
    expiresAt = Date(timeIntervalSince1970: try container.decode(Double.self, forKey: .expiresAt))
    issuedAt = try container.decodeIfPresent(Double.self, forKey: .issuedAt).map(
      Date.init(timeIntervalSince1970:))
    authTime = try container.decodeIfPresent(Double.self, forKey: .authTime).map(
      Date.init(timeIntervalSince1970:))
    nonce = try container.decodeIfPresent(String.self, forKey: .nonce)
    acr = try container.decodeIfPresent(String.self, forKey: .acr)
    amr = try container.decodeIfPresent([String].self, forKey: .amr) ?? []
    sessionID = try container.decodeIfPresent(String.self, forKey: .sessionID)
    authorizedParty = try container.decodeIfPresent(String.self, forKey: .authorizedParty)
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(issuer, forKey: .issuer)
    try container.encode(subject, forKey: .subject)
    try container.encode(audience, forKey: .audience)
    try container.encode(expiresAt.timeIntervalSince1970, forKey: .expiresAt)
    try container.encodeIfPresent(issuedAt?.timeIntervalSince1970, forKey: .issuedAt)
    try container.encodeIfPresent(authTime?.timeIntervalSince1970, forKey: .authTime)
    try container.encodeIfPresent(nonce, forKey: .nonce)
    try container.encodeIfPresent(acr, forKey: .acr)
    try container.encode(amr, forKey: .amr)
    try container.encodeIfPresent(sessionID, forKey: .sessionID)
    try container.encodeIfPresent(authorizedParty, forKey: .authorizedParty)
  }
}

/// The checks of an ID token from the token endpoint (OIDC Core 1.0, section 3.1.3.7).
///
/// The token comes directly from the token endpoint over TLS. Thus the TLS server
/// validation replaces the signature check (item 6 of section 3.1.3.7). The SDK
/// compares `iss`, `aud`, `azp`, `exp` and `nonce`.
enum IDTokenValidator {
  static func claims(of token: String) throws -> IDTokenClaims {
    let parts = token.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 3, let payload = Base64URL.decode(String(parts[1])) else {
      throw ClientError(.invalidIDToken)
    }
    do {
      return try JSONDecoder().decode(IDTokenClaims.self, from: payload)
    } catch {
      throw ClientError(.invalidIDToken)
    }
  }

  /// Validates the token and returns its claims. `nonce` is `nil` for a token of a
  /// refresh: then the token must have no other nonce than `previousNonce`.
  static func validate(
    _ token: String, issuer: String, clientID: String, nonce: String?, clockSkew: TimeInterval,
    now: Date = Date()
  ) throws -> IDTokenClaims {
    let claims = try claims(of: token)
    guard claims.issuer == issuer else { throw ClientError(.issuerMismatch) }
    guard claims.audience.contains(clientID) else { throw ClientError(.invalidIDToken) }
    if claims.audience.count > 1, claims.authorizedParty != clientID {
      throw ClientError(.invalidIDToken)
    }
    if let authorizedParty = claims.authorizedParty, authorizedParty != clientID {
      throw ClientError(.invalidIDToken)
    }
    guard claims.expiresAt.addingTimeInterval(clockSkew) > now else {
      throw ClientError(.invalidIDToken)
    }
    if let nonce {
      guard claims.nonce == nonce else { throw ClientError(.nonceMismatch) }
    }
    return claims
  }
}

/// The access token and the claims of the ID token of the session. The refresh token
/// stays in the SDK.
public struct Credentials: Sendable, Hashable {
  public let accessToken: String
  public let tokenType: String
  public let expiresAt: Date
  public let scope: String?
  /// The claims of the ID token, if the token response had an ID token.
  public let idToken: IDTokenClaims?
  /// The ID token as text, for example for `id_token_hint`.
  public let idTokenString: String?
  /// True if the session has a refresh token.
  public let canRefresh: Bool
}

extension TokenSet {
  var credentials: Credentials {
    Credentials(
      accessToken: accessToken, tokenType: tokenType, expiresAt: expiresAt, scope: scope,
      idToken: claims, idTokenString: idToken, canRefresh: refreshToken != nil)
  }
}
