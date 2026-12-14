import Foundation

// Enum values of the contract. Each type keeps unknown values: a new value of the
// server does not stop the decode (API design, section 2). Compare a value with the
// static constants.

/// The type of a flow.
public struct FlowType: RawRepresentable, Hashable, Sendable, Codable, CustomStringConvertible {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public var description: String { rawValue }

  /// Sign in, with registration through the same identifier step.
  public static let signIn = FlowType(rawValue: "sign_in")
  /// Registration only.
  public static let registration = FlowType(rawValue: "registration")
  /// A check of an email address.
  public static let verification = FlowType(rawValue: "verification")
  /// Get access back to an account.
  public static let recovery = FlowType(rawValue: "recovery")
  /// Change the profile, the credentials and the consents. Needs a session.
  public static let settings = FlowType(rawValue: "settings")
  /// Add an authentication method to the current session. Needs a session.
  public static let stepUp = FlowType(rawValue: "step_up")
  /// The confirmation of a sign-out. Browser mode only.
  public static let logout = FlowType(rawValue: "logout")
}

/// The mode of a flow. The SDK starts flows in native mode only.
public struct FlowMode: RawRepresentable, Hashable, Sendable, Codable, CustomStringConvertible {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public var description: String { rawValue }

  public static let browser = FlowMode(rawValue: "browser")
  public static let native = FlowMode(rawValue: "native")
}

/// The state of a flow.
public struct FlowState: RawRepresentable, Hashable, Sendable, Codable, CustomStringConvertible {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public var description: String { rawValue }

  public static let active = FlowState(rawValue: "active")
  public static let completed = FlowState(rawValue: "completed")
  public static let failed = FlowState(rawValue: "failed")
  public static let expired = FlowState(rawValue: "expired")
}

/// The type of an `input` node.
public struct InputType: RawRepresentable, Hashable, Sendable, Codable, CustomStringConvertible {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public var description: String { rawValue }

  public static let text = InputType(rawValue: "text")
  public static let email = InputType(rawValue: "email")
  public static let tel = InputType(rawValue: "tel")
  public static let password = InputType(rawValue: "password")
  public static let code = InputType(rawValue: "code")
  public static let checkbox = InputType(rawValue: "checkbox")
  public static let hidden = InputType(rawValue: "hidden")
}

/// The ceremony of a `passkey` node.
public struct PasskeyCeremony: RawRepresentable, Hashable, Sendable, Codable, CustomStringConvertible {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public var description: String { rawValue }

  /// Use a passkey: an assertion.
  public static let get = PasskeyCeremony(rawValue: "get")
  /// Make a passkey: a registration.
  public static let create = PasskeyCeremony(rawValue: "create")
}

/// The mediation of a `passkey` node.
public struct PasskeyMediation: RawRepresentable, Hashable, Sendable, Codable, CustomStringConvertible {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public var description: String { rawValue }

  /// The passkey shows in the AutoFill suggestions of the identifier field.
  public static let conditional = PasskeyMediation(rawValue: "conditional")
  public static let optional = PasskeyMediation(rawValue: "optional")
  public static let required = PasskeyMediation(rawValue: "required")
}

/// The type of a message.
public struct MessageType: RawRepresentable, Hashable, Sendable, Codable, CustomStringConvertible {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public var description: String { rawValue }

  public static let info = MessageType(rawValue: "info")
  public static let error = MessageType(rawValue: "error")
  public static let success = MessageType(rawValue: "success")
}
