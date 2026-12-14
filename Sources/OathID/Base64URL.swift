import Foundation

/// Base64url without padding (RFC 4648, section 5).
///
/// PKCE (RFC 7636) and the JSON forms of WebAuthn Level 3 use this encoding.
public enum Base64URL {
  /// Encodes the bytes as base64url, without padding.
  public static func encode(_ data: Data) -> String {
    data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  /// Decodes a base64url text, with or without padding.
  ///
  /// Returns `nil` if the text has a character that is not in the base64url alphabet.
  public static func decode(_ text: String) -> Data? {
    if text.contains(where: { $0 == "+" || $0 == "/" }) {
      return nil
    }
    var base64 = text.replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
    let remainder = base64.count % 4
    if remainder == 1 {
      return nil
    }
    if remainder > 0 {
      base64 += String(repeating: "=", count: 4 - remainder)
    }
    return Data(base64Encoded: base64)
  }
}
