import Foundation

/// The current session and its identity (`GET /v1/session`).
public struct SessionInfo: Sendable, Hashable, Decodable {
  /// The session ID (prefix `ses_`).
  public let id: String
  public let identity: Identity
  public let authenticatedAt: Date?
  public let expiresAt: Date?
  /// The authentication methods (RFC 8176), for example `hwk` and `user`.
  public let amr: [String]
  /// The authentication level, for example `urn:oathid:aal2`.
  public let acr: String
  /// The JSON object of the server.
  public let json: JSONValue

  /// The identity of a session.
  public struct Identity: Sendable, Hashable, Decodable {
    /// The identity ID (prefix `idn_`).
    public let id: String
    public let traits: [String: JSONValue]
    public let identifiers: [Identifier]

    enum CodingKeys: String, CodingKey { case id, traits, identifiers }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      id = try container.decode(String.self, forKey: .id)
      traits = try container.decodeIfPresent([String: JSONValue].self, forKey: .traits) ?? [:]
      identifiers = try container.decodeIfPresent([Identifier].self, forKey: .identifiers) ?? []
    }
  }

  /// An identifier of an identity, for example an email address.
  public struct Identifier: Sendable, Hashable, Decodable {
    /// `email` or `phone`. Other values can occur in a subsequent release.
    public let type: String
    public let value: String
    public let verified: Bool
  }

  enum CodingKeys: String, CodingKey {
    case id, identity, amr, acr
    case authenticatedAt = "authenticated_at"
    case expiresAt = "expires_at"
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    identity = try container.decode(Identity.self, forKey: .identity)
    authenticatedAt = try container.decodeIfPresent(String.self, forKey: .authenticatedAt).flatMap(
      RFC3339.date)
    expiresAt = try container.decodeIfPresent(String.self, forKey: .expiresAt).flatMap(RFC3339.date)
    amr = try container.decodeIfPresent([String].self, forKey: .amr) ?? []
    acr = try container.decodeIfPresent(String.self, forKey: .acr) ?? ""
    var object = try JSONValue(from: decoder).objectValue ?? [:]
    object["csrf_token"] = nil
    json = .object(object)
  }
}

/// A session of the identity of the current session (`GET /v1/sessions`).
public struct SessionSummary: Sendable, Hashable, Decodable {
  public let id: String
  /// True for the session of this app.
  public let current: Bool
  public let createdAt: Date?
  public let authenticatedAt: Date?
  public let expiresAt: Date?
  public let amr: [String]
  public let acr: String
  /// The `User-Agent` header of the request that made the session, if the server has it.
  public let userAgent: String?
  /// The client IP address of the request that made the session, if the server has it.
  public let ipAddress: String?

  enum CodingKeys: String, CodingKey {
    case id, current, amr, acr, device
    case createdAt = "created_at"
    case authenticatedAt = "authenticated_at"
    case expiresAt = "expires_at"
  }

  struct Device: Decodable {
    let userAgent: String?
    let ipAddress: String?
    enum CodingKeys: String, CodingKey {
      case userAgent = "user_agent"
      case ipAddress = "ip_address"
    }
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    current = try container.decodeIfPresent(Bool.self, forKey: .current) ?? false
    createdAt = try container.decodeIfPresent(String.self, forKey: .createdAt).flatMap(RFC3339.date)
    authenticatedAt = try container.decodeIfPresent(String.self, forKey: .authenticatedAt).flatMap(
      RFC3339.date)
    expiresAt = try container.decodeIfPresent(String.self, forKey: .expiresAt).flatMap(RFC3339.date)
    amr = try container.decodeIfPresent([String].self, forKey: .amr) ?? []
    acr = try container.decodeIfPresent(String.self, forKey: .acr) ?? ""
    let device = try container.decodeIfPresent(Device.self, forKey: .device)
    userAgent = device?.userAgent
    ipAddress = device?.ipAddress
  }
}

/// A page of a list.
public struct Page<Item: Sendable & Hashable & Decodable>: Sendable, Hashable, Decodable {
  public let data: [Item]
  /// The cursor of the next page, or `nil` if the list has no more items.
  public let nextCursor: String?

  enum CodingKeys: String, CodingKey {
    case data
    case nextCursor = "next_cursor"
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    data = try container.decodeIfPresent([Item].self, forKey: .data) ?? []
    let cursor = try container.decodeIfPresent(String.self, forKey: .nextCursor)
    nextCursor = (cursor?.isEmpty ?? true) ? nil : cursor
  }
}
