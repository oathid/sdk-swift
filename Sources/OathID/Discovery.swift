import Foundation

/// The OIDC discovery document of the tenant (`/.well-known/openid-configuration`).
struct DiscoveryDocument: Decodable, Sendable {
  let issuer: String
  let authorizationEndpoint: String
  let tokenEndpoint: String
  let revocationEndpoint: String?
  let endSessionEndpoint: String?

  enum CodingKeys: String, CodingKey {
    case issuer
    case authorizationEndpoint = "authorization_endpoint"
    case tokenEndpoint = "token_endpoint"
    case revocationEndpoint = "revocation_endpoint"
    case endSessionEndpoint = "end_session_endpoint"
  }
}

/// Reads the discovery document one time and keeps it.
actor Discovery {
  private let api: APIClient
  private let issuer: String
  private var document: DiscoveryDocument?

  init(api: APIClient, issuer: String) {
    self.api = api
    self.issuer = issuer
  }

  /// The document. The `issuer` of the document must be the configured issuer
  /// (RFC 8414, section 3.3).
  func get() async throws -> DiscoveryDocument {
    if let document { return document }
    let response = try await api.send(method: "GET", url: api.url("/.well-known/openid-configuration"))
    guard response.status == 200 else { throw response.error() }
    let document = try api.decode(DiscoveryDocument.self, from: response)
    var documentIssuer = document.issuer
    while documentIssuer.hasSuffix("/") { documentIssuer.removeLast() }
    guard documentIssuer == issuer else {
      throw ClientError(.issuerMismatch, traceID: response.traceID)
    }
    self.document = document
    return document
  }
}
