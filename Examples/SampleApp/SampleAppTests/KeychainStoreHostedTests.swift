import Foundation
import OathID
import Security
import Testing

// The Keychain tests of the SDK. They run in the sample app as the host, because the
// Keychain needs the entitlements of an app. A package test bundle on the simulator
// gets errSecMissingEntitlement (-34018). These tests do not skip: CI fails if the
// Keychain is not available.
@Suite("Keychain store in an app")
struct KeychainStoreHostedTests {
  private let store = KeychainStore(service: "dev.oathid.sample.tests.\(UUID().uuidString)")

  @Test func writeReadReplaceDelete() throws {
    #expect(try store.read("k") == nil)
    try store.write(Data("one".utf8), for: "k")
    #expect(try store.read("k") == Data("one".utf8))
    try store.write(Data("two".utf8), for: "k")
    #expect(try store.read("k") == Data("two".utf8))
    try store.delete("k")
    #expect(try store.read("k") == nil)
    try store.delete("k")
  }

  @Test func accessibilityIsAfterFirstUnlockThisDeviceOnly() throws {
    try store.write(Data("v".utf8), for: "a")
    defer { try? store.delete("a") }
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: store.service,
      kSecAttrAccount as String: "a",
      kSecReturnAttributes as String: true,
      kSecUseDataProtectionKeychain as String: true,
    ]
    var item: CFTypeRef?
    #expect(SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess)
    let attributes = try #require(item as? [String: Any])
    #expect(
      attributes[kSecAttrAccessible as String] as? String
        == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
  }

  @Test func storesAreSeparateForEachService() throws {
    let other = KeychainStore(service: "dev.oathid.sample.tests.\(UUID().uuidString)")
    try store.write(Data("one".utf8), for: "k")
    defer { try? store.delete("k") }
    #expect(try other.read("k") == nil)
  }
}
