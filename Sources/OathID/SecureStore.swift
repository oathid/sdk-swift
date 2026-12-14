import Foundation
import Security

/// A store for secret values: the flow tokens, the PKCE verifiers and the tokens of the
/// session.
///
/// The default is ``KeychainStore``. A test can use `InMemorySecureStore` of the
/// package `OathIDTesting`.
public protocol SecureStore: Sendable {
  /// The value for the key, or `nil` if the store has no value for it.
  func read(_ key: String) throws -> Data?
  /// Writes the value for the key. It replaces a value that exists.
  func write(_ value: Data, for key: String) throws
  /// Removes the value for the key. No error if the store has no value for it.
  func delete(_ key: String) throws
}

/// The Keychain of the device, for this device only.
///
/// Each item is a generic password with the accessibility
/// `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`: a backup to a different device
/// does not restore it, and the app can read it in the background after the first
/// unlock.
public struct KeychainStore: SecureStore {
  /// The `kSecAttrService` of the items.
  public let service: String
  /// The Keychain access group, for apps that share the session. `nil` gives the
  /// default group of the app.
  public let accessGroup: String?

  public init(service: String = "dev.oathid.sdk", accessGroup: String? = nil) {
    self.service = service
    self.accessGroup = accessGroup
  }

  private func query(_ key: String) -> [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key,
      kSecUseDataProtectionKeychain as String: true,
    ]
    if let accessGroup {
      query[kSecAttrAccessGroup as String] = accessGroup
    }
    return query
  }

  public func read(_ key: String) throws -> Data? {
    var query = query(key)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    switch status {
    case errSecSuccess:
      return item as? Data
    case errSecItemNotFound:
      return nil
    default:
      throw KeychainError(status: status)
    }
  }

  public func write(_ value: Data, for key: String) throws {
    let attributes: [String: Any] = [
      kSecValueData as String: value,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    let status = SecItemUpdate(query(key) as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      var add = query(key)
      add.merge(attributes) { _, new in new }
      let addStatus = SecItemAdd(add as CFDictionary, nil)
      guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
    } else if status != errSecSuccess {
      throw KeychainError(status: status)
    }
  }

  public func delete(_ key: String) throws {
    let status = SecItemDelete(query(key) as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw KeychainError(status: status)
    }
  }
}

/// A Keychain function returned an error status.
public struct KeychainError: OathIDError {
  public let code = "store_failed"
  public let traceID: String? = nil
  /// The `OSStatus` of the Keychain function.
  public let status: Int32
}
