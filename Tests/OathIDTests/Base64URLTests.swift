import Foundation
import Testing

@testable import OathID

@Suite("Base64url (RFC 4648, section 5)")
struct Base64URLTests {
  // The test vectors of RFC 4648, section 10, without padding.
  @Test(arguments: [
    ("", ""),
    ("f", "Zg"),
    ("fo", "Zm8"),
    ("foo", "Zm9v"),
    ("foob", "Zm9vYg"),
    ("fooba", "Zm9vYmE"),
    ("foobar", "Zm9vYmFy"),
  ])
  func rfc4648Vectors(plain: String, encoded: String) throws {
    #expect(Base64URL.encode(Data(plain.utf8)) == encoded)
    let decoded = try #require(Base64URL.decode(encoded))
    #expect(String(decoding: decoded, as: UTF8.self) == plain)
  }

  @Test func usesTheURLAlphabet() {
    let data = Data([0xFB, 0xFF, 0xBF])
    #expect(Base64URL.encode(data) == "-_-_")
    #expect(Base64URL.decode("-_-_") == data)
  }

  @Test func acceptsPadding() {
    #expect(Base64URL.decode("Zg==") == Data("f".utf8))
  }

  @Test func refusesTheStandardAlphabet() {
    #expect(Base64URL.decode("+/+/") == nil)
  }

  @Test func refusesAnIncorrectLength() {
    #expect(Base64URL.decode("Zm9vY") == nil)
  }
}
