import Foundation

/// A UI node of a step.
///
/// Show the node types that the app knows. A new node type occurs only when the tenant
/// enables the feature that uses it, and the SDK keeps it as ``unknown(_:)``.
public enum Node: Sendable, Hashable {
  case input(InputNode)
  case button(ButtonNode)
  case passkey(PasskeyNode)
  case text(TextNode)
  case image(ImageNode)
  /// A node type that this version of the SDK does not know.
  case unknown(UnknownNode)

  /// The node name. The value keys of a submit are the node names.
  public var name: String {
    switch self {
    case .input(let node): node.name
    case .button(let node): node.name
    case .passkey(let node): node.name
    case .text(let node): node.name
    case .image(let node): node.name
    case .unknown(let node): node.name
    }
  }

  /// The group of the node, for example `totp`, or `nil` for the default group.
  public var group: String? {
    switch self {
    case .input(let node): node.group
    case .button(let node): node.group
    case .passkey(let node): node.group
    case .text(let node): node.group
    case .image(let node): node.group
    case .unknown(let node): node.group
    }
  }

  /// The messages of the node.
  public var messages: [Message] {
    switch self {
    case .input(let node): node.messages
    case .button(let node): node.messages
    case .passkey(let node): node.messages
    case .text(let node): node.messages
    case .image(let node): node.messages
    case .unknown(let node): node.messages
    }
  }

  /// The value of `type` in the JSON object.
  public var type: String {
    switch self {
    case .input: "input"
    case .button: "button"
    case .passkey: "passkey"
    case .text: "text"
    case .image: "image"
    case .unknown(let node): node.type
    }
  }
}

/// A field.
public struct InputNode: Sendable, Hashable, Decodable {
  public let name: String
  public let group: String?
  public let inputType: InputType
  public let required: Bool
  /// A value to show in the field, for example the identifier.
  public let value: String?
  public let label: Label
  /// Attributes for the field, for example `autocomplete` or `maxlength`.
  public let attributes: [String: String]
  public let messages: [Message]

  enum CodingKeys: String, CodingKey {
    case name, group, required, value, label, attributes, messages
    case inputType = "input_type"
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    name = try container.decode(String.self, forKey: .name)
    group = try container.decodeIfPresent(String.self, forKey: .group)
    inputType = try container.decode(InputType.self, forKey: .inputType)
    required = try container.decodeIfPresent(Bool.self, forKey: .required) ?? false
    value = try container.decodeIfPresent(String.self, forKey: .value)
    label = try container.decode(Label.self, forKey: .label)
    attributes = try container.decodeIfPresent([String: String].self, forKey: .attributes) ?? [:]
    messages = try container.decodeIfPresent([Message].self, forKey: .messages) ?? []
  }
}

/// A submit button. A submit sends its ``name`` with its ``value``.
public struct ButtonNode: Sendable, Hashable, Decodable {
  public let name: String
  public let group: String?
  public let value: String
  public let label: Label
  public let messages: [Message]

  enum CodingKeys: String, CodingKey { case name, group, value, label, messages }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    name = try container.decode(String.self, forKey: .name)
    group = try container.decodeIfPresent(String.self, forKey: .group)
    value = try container.decode(String.self, forKey: .value)
    label = try container.decode(Label.self, forKey: .label)
    messages = try container.decodeIfPresent([Message].self, forKey: .messages) ?? []
  }
}

/// A WebAuthn ceremony.
///
/// ``options`` is the JSON form of `PublicKeyCredentialRequestOptions` (`get`) or
/// `PublicKeyCredentialCreationOptions` (`create`) of WebAuthn Level 3.
public struct PasskeyNode: Sendable, Hashable, Decodable {
  public let name: String
  public let group: String?
  public let ceremony: PasskeyCeremony
  public let mediation: PasskeyMediation
  public let options: JSONValue
  public let label: Label?
  public let messages: [Message]

  enum CodingKeys: String, CodingKey { case name, group, ceremony, mediation, options, label, messages }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    name = try container.decode(String.self, forKey: .name)
    group = try container.decodeIfPresent(String.self, forKey: .group)
    ceremony = try container.decode(PasskeyCeremony.self, forKey: .ceremony)
    mediation = try container.decodeIfPresent(PasskeyMediation.self, forKey: .mediation) ?? .optional
    options = try container.decode(JSONValue.self, forKey: .options)
    label = try container.decodeIfPresent(Label.self, forKey: .label)
    messages = try container.decodeIfPresent([Message].self, forKey: .messages) ?? []
  }
}

/// A message for the person, for example "We sent a code to a...@example.com".
public struct TextNode: Sendable, Hashable, Decodable {
  public let name: String
  public let group: String?
  public let text: Message
  /// Values that the person must keep, for example the recovery codes. Show them as a
  /// list, with a copy button.
  public let values: [String]?
  public let messages: [Message]

  enum CodingKeys: String, CodingKey { case name, group, text, values, messages }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    name = try container.decode(String.self, forKey: .name)
    group = try container.decodeIfPresent(String.self, forKey: .group)
    text = try container.decode(Message.self, forKey: .text)
    values = try container.decodeIfPresent([String].self, forKey: .values)
    messages = try container.decodeIfPresent([Message].self, forKey: .messages) ?? []
  }
}

/// An image, for example the QR code of the key of an authenticator app.
public struct ImageNode: Sendable, Hashable, Decodable {
  public let name: String
  public let group: String?
  /// A `data:` URL. The server sends `image/png`.
  public let src: String
  public let width: Int?
  public let height: Int?
  /// The text alternative of the image.
  public let label: Label
  /// The content of the image as text, for a person who cannot scan it.
  public let value: String?
  public let valueLabel: Label?
  public let messages: [Message]

  enum CodingKeys: String, CodingKey {
    case name, group, src, width, height, label, value, messages
    case valueLabel = "value_label"
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    name = try container.decode(String.self, forKey: .name)
    group = try container.decodeIfPresent(String.self, forKey: .group)
    src = try container.decode(String.self, forKey: .src)
    width = try container.decodeIfPresent(Int.self, forKey: .width)
    height = try container.decodeIfPresent(Int.self, forKey: .height)
    label = try container.decode(Label.self, forKey: .label)
    value = try container.decodeIfPresent(String.self, forKey: .value)
    valueLabel = try container.decodeIfPresent(Label.self, forKey: .valueLabel)
    messages = try container.decodeIfPresent([Message].self, forKey: .messages) ?? []
  }

  /// The bytes of the image, if ``src`` is a base64 `data:` URL.
  public var imageData: Data? {
    guard src.hasPrefix("data:"), let comma = src.firstIndex(of: ","),
      src[src.startIndex..<comma].hasSuffix(";base64")
    else { return nil }
    return Data(base64Encoded: String(src[src.index(after: comma)...]))
  }
}

/// A node of a type that this version of the SDK does not know.
public struct UnknownNode: Sendable, Hashable {
  public let type: String
  public let name: String
  public let group: String?
  public let messages: [Message]
  /// The JSON object of the node.
  public let json: JSONValue
}

extension Node: Decodable {
  enum CodingKeys: String, CodingKey { case type, name, group, messages }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let type = try container.decode(String.self, forKey: .type)
    switch type {
    case "input": self = .input(try InputNode(from: decoder))
    case "button": self = .button(try ButtonNode(from: decoder))
    case "passkey": self = .passkey(try PasskeyNode(from: decoder))
    case "text": self = .text(try TextNode(from: decoder))
    case "image": self = .image(try ImageNode(from: decoder))
    default:
      self = .unknown(
        UnknownNode(
          type: type,
          name: try container.decodeIfPresent(String.self, forKey: .name) ?? "",
          group: try container.decodeIfPresent(String.self, forKey: .group),
          messages: (try? container.decodeIfPresent([Message].self, forKey: .messages)) ?? [],
          json: try JSONValue(from: decoder)))
    }
  }
}
