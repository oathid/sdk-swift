import Foundation

/// A flow of the Flow API: its current step, or its result.
///
/// The app shows the nodes of the current step with its own screens, and sends the
/// values of the step with ``OathIDClient/submit(_:values:)``. The decode keeps unknown
/// fields out, and keeps unknown node types and result types as `unknown` cases.
public struct Flow: Sendable, Hashable {
  /// The flow ID (prefix `flw_`). Do not parse it.
  public let id: String
  public let type: FlowType
  public let mode: FlowMode
  public let state: FlowState
  public let clientID: String?
  /// The locale of the flow (BCP 47), for example `fr-CA`.
  public let locale: String
  public let issuedAt: Date?
  public let expiresAt: Date
  /// The current step, or `nil` when the flow has a result.
  public let step: Step?
  /// The result, or `nil` while the flow has a current step.
  public let result: FlowResult?

  /// The JSON object of the server, without the secret members `flow_token` and
  /// `csrf_token`. A bridge to another language sends this object, thus a new optional
  /// field goes through the bridge without a change of the bridge.
  public let json: JSONValue

  /// The flow token of the start response. Only the SDK uses it.
  let flowToken: String?

  /// True if a node or the step has a message of the type `error`.
  public var hasErrors: Bool {
    !messages(ofType: .error).isEmpty
  }

  /// The messages of the step and of all its nodes, in the sequence of the nodes. The
  /// step messages come first. With a type, only the messages of that type.
  public func messages(ofType type: MessageType? = nil) -> [Message] {
    guard let step else { return [] }
    let all = step.messages + step.nodes.flatMap(\.messages)
    guard let type else { return all }
    return all.filter { $0.type == type }
  }

  /// The JSON text of ``json``.
  public func jsonData() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return try encoder.encode(json)
  }
}

/// The current step of a flow.
public struct Step: Sendable, Hashable, Decodable {
  /// The step name, for example `identifier` or `code`. Send it with the submit.
  public let name: String
  public let nodes: [Node]
  public let messages: [Message]

  public init(name: String, nodes: [Node], messages: [Message]) {
    self.name = name
    self.nodes = nodes
    self.messages = messages
  }

  enum CodingKeys: String, CodingKey { case name, nodes, messages }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    name = try container.decode(String.self, forKey: .name)
    nodes = try container.decodeIfPresent([Node].self, forKey: .nodes) ?? []
    messages = try container.decodeIfPresent([Message].self, forKey: .messages) ?? []
  }

  /// The first node with the name.
  public func node(named name: String) -> Node? {
    nodes.first { $0.name == name }
  }

  /// The nodes of a group. A node without a group belongs to the group `nil`.
  public func nodes(inGroup group: String?) -> [Node] {
    nodes.filter { $0.group == group }
  }
}

/// A label: the translation key and the default English text.
///
/// Show the text of your own translation file for ``key``. Use ``text`` only as the
/// fallback. Placeholders in the form `{name}` take the values of ``context``.
public struct Label: Sendable, Hashable, Decodable {
  public let key: String
  public let text: String
  public let context: [String: JSONValue]?

  public init(key: String, text: String, context: [String: JSONValue]? = nil) {
    self.key = key
    self.text = text
    self.context = context
  }
}

/// A message of a step or of a node.
public struct Message: Sendable, Hashable, Decodable {
  /// The translation key, for example `error.code_invalid`. Use the key in the logic of
  /// the app, never the text.
  public let key: String
  /// The default text in English.
  public let text: String
  public let type: MessageType
  public let context: [String: JSONValue]?

  public init(key: String, text: String, type: MessageType, context: [String: JSONValue]? = nil) {
    self.key = key
    self.text = text
    self.type = type
    self.context = context
  }
}

/// The result of a flow.
public enum FlowResult: Sendable, Hashable {
  /// Continue at `redirectTo`, or close the screen when it is `nil`. The `verification`
  /// and `settings` flows give this result in native mode.
  case redirect(redirectTo: String?)
  /// Browser mode: the server set the session cookie.
  case session(sessionID: String, redirectTo: String?)
  /// Native mode: the SDK gets the tokens with this code and the PKCE verifier.
  case authorizationCode(code: String, state: String?)
  /// The session ended.
  case signedOut(redirectTo: String?)
  /// A result type that this version of the SDK does not know.
  case unknown(type: String, json: JSONValue)

  /// The value of `type` in the JSON object.
  public var type: String {
    switch self {
    case .redirect: "redirect"
    case .session: "session"
    case .authorizationCode: "authorization_code"
    case .signedOut: "signed_out"
    case .unknown(let type, _): type
    }
  }
}

extension FlowResult: Decodable {
  enum CodingKeys: String, CodingKey {
    case type, code, state
    case redirectTo = "redirect_to"
    case sessionID = "session_id"
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let type = try container.decode(String.self, forKey: .type)
    switch type {
    case "redirect":
      self = .redirect(redirectTo: try container.decodeIfPresent(String.self, forKey: .redirectTo))
    case "session":
      self = .session(
        sessionID: try container.decode(String.self, forKey: .sessionID),
        redirectTo: try container.decodeIfPresent(String.self, forKey: .redirectTo))
    case "authorization_code":
      self = .authorizationCode(
        code: try container.decode(String.self, forKey: .code),
        state: try container.decodeIfPresent(String.self, forKey: .state))
    case "signed_out":
      self = .signedOut(redirectTo: try container.decodeIfPresent(String.self, forKey: .redirectTo))
    default:
      self = .unknown(type: type, json: try JSONValue(from: decoder))
    }
  }
}

extension Flow: Decodable {
  enum CodingKeys: String, CodingKey {
    case id, type, mode, state, locale, step, result
    case clientID = "client_id"
    case issuedAt = "issued_at"
    case expiresAt = "expires_at"
    case flowToken = "flow_token"
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    type = try container.decode(FlowType.self, forKey: .type)
    // The previous API version can omit the mode. The SDK uses native mode only.
    mode = try container.decodeIfPresent(FlowMode.self, forKey: .mode) ?? .native
    state = try container.decode(FlowState.self, forKey: .state)
    clientID = try container.decodeIfPresent(String.self, forKey: .clientID)
    locale = try container.decodeIfPresent(String.self, forKey: .locale) ?? ""
    issuedAt = try container.decodeIfPresent(String.self, forKey: .issuedAt).flatMap(RFC3339.date)
    let expires = try container.decode(String.self, forKey: .expiresAt)
    guard let expiresAt = RFC3339.date(expires) else {
      throw DecodingError.dataCorruptedError(
        forKey: .expiresAt, in: container, debugDescription: "Not an RFC 3339 time.")
    }
    self.expiresAt = expiresAt
    step = try container.decodeIfPresent(Step.self, forKey: .step)
    result = try container.decodeIfPresent(FlowResult.self, forKey: .result)
    flowToken = try container.decodeIfPresent(String.self, forKey: .flowToken)
    var object = try JSONValue(from: decoder).objectValue ?? [:]
    object["flow_token"] = nil
    object["csrf_token"] = nil
    json = .object(object)
  }
}

/// RFC 3339 times, with or without fractional seconds.
enum RFC3339 {
  static func date(_ text: String) -> Date? {
    if let date = try? Date(text, strategy: .iso8601) {
      return date
    }
    return try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
  }
}
