import Foundation

/// The challenge `insufficient_user_authentication` of RFC 9470 in a `WWW-Authenticate`
/// header.
///
/// Example: `Bearer error="insufficient_user_authentication",
/// error_description="A different authentication level is required",
/// acr_values="urn:oathid:aal2"`.
public struct StepUpChallenge: Sendable, Hashable {
  /// The `acr_values` of the challenge, in the sequence of preference.
  public let acrValues: [String]
  /// The `max_age` of the challenge, in seconds.
  public let maxAge: Int?

  /// The challenge of the response, if it has a `WWW-Authenticate` header with the error
  /// `insufficient_user_authentication`.
  public static func parse(_ response: HTTPURLResponse) -> StepUpChallenge? {
    guard let header = response.value(forHTTPHeaderField: "WWW-Authenticate") else { return nil }
    return parse(header: header)
  }

  /// The challenge of a `WWW-Authenticate` value.
  public static func parse(header: String) -> StepUpChallenge? {
    for challenge in AuthenticateHeader.challenges(header) where challenge.scheme.lowercased() == "bearer" {
      guard challenge.parameters["error"] == "insufficient_user_authentication" else { continue }
      let acrValues = (challenge.parameters["acr_values"] ?? "")
        .split(separator: " ", omittingEmptySubsequences: true).map(String.init)
      // A decimal integer of 0 or more: Int("+5") and Int("-1") are not values.
      let maxAge = challenge.parameters["max_age"].flatMap { text in
        !text.isEmpty && text.allSatisfy({ $0.isASCII && $0.isNumber }) ? Int(text) : nil
      }
      return StepUpChallenge(acrValues: acrValues, maxAge: maxAge)
    }
    return nil
  }
}

/// The parser of `WWW-Authenticate` (RFC 9110, section 11.6.1): one or more challenges,
/// each with a scheme and auth parameters. A parameter value is a token or a quoted
/// string.
enum AuthenticateHeader {
  struct Challenge {
    let scheme: String
    var parameters: [String: String]
  }

  static func challenges(_ header: String) -> [Challenge] {
    var result: [Challenge] = []
    var scanner = Substring(header)
    while true {
      skip(&scanner, while: { $0 == " " || $0 == "," || $0 == "\t" })
      guard !scanner.isEmpty else { break }
      let scheme = token(&scanner)
      guard !scheme.isEmpty else {
        // A character that cannot start a challenge, for example the "=" of a
        // token68: ignore it.
        scanner.removeFirst()
        continue
      }
      var challenge = Challenge(scheme: scheme, parameters: [:])
      while true {
        skip(&scanner, while: { $0 == " " || $0 == "\t" })
        let mark = scanner
        let name = token(&scanner)
        skip(&scanner, while: { $0 == " " || $0 == "\t" })
        guard !name.isEmpty, scanner.first == "=" else {
          // Not a parameter: the next challenge starts here.
          scanner = mark
          break
        }
        scanner.removeFirst()
        skip(&scanner, while: { $0 == " " || $0 == "\t" })
        let value = scanner.first == "\"" ? quoted(&scanner) : unquoted(&scanner)
        challenge.parameters[name.lowercased()] = value
        skip(&scanner, while: { $0 == " " || $0 == "\t" })
        if scanner.first == "," {
          scanner.removeFirst()
        } else {
          break
        }
      }
      result.append(challenge)
    }
    return result
  }

  private static func skip(_ text: inout Substring, while predicate: (Character) -> Bool) {
    while let first = text.first, predicate(first) { text.removeFirst() }
  }

  private static func token(_ text: inout Substring) -> String {
    let allowed = Set("!#$%&'*+-.^_`|~0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ/")
    var value = ""
    while let first = text.first, allowed.contains(first) {
      value.append(first)
      text.removeFirst()
    }
    return value
  }

  /// A value without quotes: it ends at the next comma or space (contract vectors,
  /// www-authenticate.json). Thus `acr_values=urn:oathid:aal2` keeps its colons.
  private static func unquoted(_ text: inout Substring) -> String {
    var value = ""
    while let first = text.first, first != ",", !first.isWhitespace {
      value.append(first)
      text.removeFirst()
    }
    return value
  }

  private static func quoted(_ text: inout Substring) -> String {
    text.removeFirst()
    var value = ""
    while let first = text.first {
      text.removeFirst()
      if first == "\\", let next = text.first {
        value.append(next)
        text.removeFirst()
      } else if first == "\"" {
        break
      } else {
        value.append(first)
      }
    }
    return value
  }
}
