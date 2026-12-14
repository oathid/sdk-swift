import Foundation
import Testing

@testable import OathID

// The data protection Keychain needs an entitlement. On macOS and in a test bundle
// without a host app on the iOS simulator, the Keychain gives errSecMissingEntitlement
// (-34018). Thus this suite runs only where the Keychain is available: the hosted unit
// tests of the sample app in Examples/ run it on the iOS simulator.
#if os(iOS)
  enum KeychainProbe {
    static let available: Bool = {
      let store = KeychainStore(service: "dev.oathid.sdk.tests.probe")
      defer { try? store.delete("probe") }
      return (try? store.write(Data([1]), for: "probe")) != nil
    }()
  }

  @Suite(
    "Keychain store",
    .enabled(if: KeychainProbe.available, "The Keychain needs a host app with an entitlement."))
  struct KeychainStoreTests {
    private let store = KeychainStore(service: "dev.oathid.sdk.tests.\(UUID().uuidString)")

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

    @Test func accessibilityIsThisDeviceOnly() throws {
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

    @Test func fullSignInWithTheKeychain() async throws {
      let server = FakeSignInServer()
      let oathid = OathIDClient(
        configuration: Fixtures.configuration, store: store, transport: server.transport, logSink: NoLogSink()
      )
      var flow = try await oathid.start(.signIn)
      flow = try await oathid.submit(
        flow, values: ["identifier": .string(server.email), "method": "email_code"])
      let restarted = OathIDClient(
        configuration: Fixtures.configuration, store: store, transport: server.transport, logSink: NoLogSink()
      )
      let resumed = try #require(try await restarted.resume(.signIn))
      _ = try await restarted.submit(resumed, values: ["code": .string(server.code)])
      #expect(try await restarted.session.accessToken() == server.accessToken)
      server.transport.always("DELETE", "/v1/session", .empty(204))
      server.transport.always("POST", "/oauth2/revoke", .empty(200))
      await restarted.signOut()
      #expect(try store.read(Fixtures.configuration.storeKey("tokens")) == nil)
    }
  }
#endif
