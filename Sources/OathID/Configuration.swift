import Foundation

/// The configuration of an ``OathIDClient``.
public struct OathIDConfiguration: Sendable, Hashable {
  /// The issuer URL of the tenant, for example `https://login.example.com` or
  /// `https://id.example.com/t/shop`.
  public var issuer: URL
  /// The ID of the client (prefix `cli_`). A native flow needs a client with the
  /// first-party flag.
  public var clientID: String
  /// The redirect URI of the client. The browser sign-in needs it. A native flow sends
  /// it if it is set, and the token request then sends the same value.
  public var redirectURI: String?
  /// The scopes of the tokens. Add `offline_access` to get a refresh token.
  public var scopes: [String]
  /// The locale of the flows (BCP 47). `nil` gives the first preferred language of the
  /// device.
  public var locale: String?
  /// The time before the expiry of the access token when the SDK refreshes it, in
  /// seconds.
  public var refreshMargin: TimeInterval
  /// The permitted difference between the clock of the device and the clock of the
  /// server, in seconds, for the check of the ID token.
  public var clockSkew: TimeInterval

  public init(
    issuer: URL, clientID: String, redirectURI: String? = nil,
    scopes: [String] = ["openid", "offline_access"], locale: String? = nil,
    refreshMargin: TimeInterval = 30, clockSkew: TimeInterval = 120
  ) {
    self.issuer = issuer
    self.clientID = clientID
    self.redirectURI = redirectURI
    self.scopes = scopes
    self.locale = locale
    self.refreshMargin = refreshMargin
    self.clockSkew = clockSkew
  }

  /// The issuer as text, without a slash at the end.
  var issuerString: String {
    var text = issuer.absoluteString
    while text.hasSuffix("/") { text.removeLast() }
    return text
  }

  /// The key of a value in the secure store. The issuer and the client make the key
  /// different for each tenant and client.
  func storeKey(_ name: String) -> String {
    "oathid|\(issuerString)|\(clientID)|\(name)"
  }
}
