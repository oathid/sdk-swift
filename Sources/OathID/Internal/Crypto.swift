import CryptoKit
import Foundation
import Security

/// Random values from the random source of the platform.
enum Random {
  /// The bytes from `SecRandomCopyBytes`.
  static func bytes(_ count: Int) throws -> Data {
    var data = Data(count: count)
    let status = data.withUnsafeMutableBytes { buffer -> Int32 in
      guard let base = buffer.baseAddress else { return errSecParam }
      return SecRandomCopyBytes(kSecRandomDefault, count, base)
    }
    guard status == errSecSuccess else { throw ClientError(.randomFailed) }
    return data
  }

  /// A base64url text of `count` random bytes.
  static func token(_ count: Int = 32) throws -> String {
    Base64URL.encode(try bytes(count))
  }
}

/// A PKCE pair with the method S256 (RFC 7636).
struct PKCE: Sendable, Equatable {
  /// The verifier: 32 random bytes as base64url (43 characters).
  let verifier: String
  /// The challenge: the base64url SHA-256 of the verifier.
  let challenge: String
  let method = "S256"

  init(verifier: String) {
    self.verifier = verifier
    self.challenge = PKCE.challenge(for: verifier)
  }

  /// A new pair from the random source of the platform.
  static func make() throws -> PKCE {
    PKCE(verifier: try Random.token(32))
  }

  static func challenge(for verifier: String) -> String {
    Base64URL.encode(Data(SHA256.hash(data: Data(verifier.utf8))))
  }
}
