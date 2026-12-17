import CryptoKit
import Foundation
import XCTest

/// The settings of the end-to-end tests. xcodebuild gives the test runner each
/// variable with the prefix `TEST_RUNNER_`, without the prefix.
enum E2E {
  static let environment = ProcessInfo.processInfo.environment
  static let issuer = environment["OATHID_ISSUER"] ?? "http://localhost:8000"
  static let mailpit = environment["MAILPIT_URL"] ?? "http://127.0.0.1:8025"

  /// A new email address for each test: the tests do not share identities.
  static func newEmail(_ label: String) -> String {
    "e2e-\(label)-\(UUID().uuidString.prefix(8).lowercased())@example.com"
  }
}

/// Reads the email codes from the API of Mailpit.
final class Mailpit: @unchecked Sendable {
  private var used: Set<String> = []

  /// The code of the newest email to the address that the test did not use, after a
  /// wait of a maximum of `timeout` seconds.
  /// A request of Mailpit that fails does not stop the wait: a busy runner can give no
  /// answer to one request. If the last request failed, the error of the wait gives it.
  func code(for address: String, timeout: TimeInterval = 30) throws -> String {
    let deadline = Date().addingTimeInterval(timeout)
    var lastError: Error?
    while Date() < deadline {
      do {
        if let (id, code) = try newestCode(for: address), !used.contains(id) {
          used.insert(id)
          return code
        }
        // Mailpit answered: the email did not arrive, and an earlier failed request is
        // not the cause.
        lastError = nil
      } catch {
        lastError = error
      }
      Thread.sleep(forTimeInterval: 0.5)
    }
    let cause = lastError.map { " The last request failed: \($0)" } ?? ""
    throw E2EError("No new email with a code to \(address) in \(Int(timeout)) s.\(cause)")
  }

  private func newestCode(for address: String) throws -> (String, String)? {
    var components = URLComponents(string: "\(E2E.mailpit)/api/v1/search")
    components?.queryItems = [
      URLQueryItem(name: "query", value: "to:\"\(address)\""), URLQueryItem(name: "limit", value: "5"),
    ]
    guard let url = components?.url else { throw E2EError("No Mailpit URL.") }
    let search = try json(url)
    guard let messages = search["messages"] as? [[String: Any]] else { return nil }
    for message in messages {
      guard let id = message["ID"] as? String, !used.contains(id) else { continue }
      guard let messageURL = URL(string: "\(E2E.mailpit)/api/v1/message/\(id)") else { continue }
      let body = try json(messageURL)
      let text = body["Text"] as? String ?? ""
      if let match = text.firstMatch(of: /Your code is ([0-9]{6})/) {
        return (id, String(match.1))
      }
    }
    return nil
  }

  private func json(_ url: URL) throws -> [String: Any] {
    let semaphore = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var result: Data?
    nonisolated(unsafe) var failure: Error?
    let task = URLSession.shared.dataTask(with: url) { data, _, error in
      result = data
      failure = error
      semaphore.signal()
    }
    task.resume()
    if semaphore.wait(timeout: .now() + 10) == .timedOut {
      task.cancel()
      throw E2EError("Mailpit did not answer at \(url) in 10 s.")
    }
    guard let data = result, let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
      throw E2EError("Mailpit did not answer at \(url): \(failure.map { "\($0)" } ?? "no data").")
    }
    return object
  }
}

/// TOTP (RFC 6238) with SHA-1, 6 digits and a period of 30 s.
enum TOTP {
  static func code(secret: String, time: Date = Date()) throws -> String {
    guard let key = base32Decode(secret) else { throw E2EError("The TOTP key is not base32.") }
    var counter = UInt64(time.timeIntervalSince1970 / 30).bigEndian
    let message = Data(bytes: &counter, count: 8)
    let mac = Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: SymmetricKey(data: key)))
    let offset = Int(mac[19] & 0x0f)
    let value =
      (UInt32(mac[offset] & 0x7f) << 24) | (UInt32(mac[offset + 1]) << 16) | (UInt32(mac[offset + 2]) << 8)
      | UInt32(mac[offset + 3])
    return String(format: "%06d", value % 1_000_000)
  }

  /// The time step of a time.
  static func step(_ time: Date = Date()) -> Int { Int(time.timeIntervalSince1970 / 30) }

  static func base32Decode(_ text: String) -> Data? {
    let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
    var bits = 0
    var value = 0
    var output = Data()
    for character in text.uppercased() where character != "=" && character != " " {
      guard let index = alphabet.firstIndex(of: character) else { return nil }
      value = (value << 5) | index
      bits += 5
      if bits >= 8 {
        output.append(UInt8((value >> (bits - 8)) & 0xff))
        bits -= 8
      }
    }
    return output
  }
}

struct E2EError: Error, CustomStringConvertible {
  let description: String
  init(_ description: String) { self.description = description }
}

/// The base class of the end-to-end tests: the app, and the actions on its nodes.
class E2ETestCase: XCTestCase {
  var app: XCUIApplication!
  let mailpit = Mailpit()
  /// The Keychain service of this test. A new launch with the same service keeps the
  /// tokens and the flows.
  var storeService = "dev.oathid.sample.e2e.\(UUID().uuidString)"

  override func setUpWithError() throws {
    continueAfterFailure = false
    launch()
  }

  func launch() {
    app = XCUIApplication()
    app.launchEnvironment["OATHID_ISSUER"] = E2E.issuer
    app.launchEnvironment["OATHID_STORE_SERVICE"] = storeService
    app.launch()
    XCTAssertTrue(element("session.state").waitForExistence(timeout: 30), "The app did not start.")
    waitForIdle()
  }

  func element(_ id: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: id).firstMatch
  }

  /// The element, after a scroll of the list until it is visible. The list makes its
  /// cells only near the visible part.
  @discardableResult
  func visible(_ id: String, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line)
    -> XCUIElement
  {
    let target = element(id)
    _ = target.waitForExistence(timeout: timeout)
    for attempt in 0..<14 {
      if target.exists && target.isHittable && aboveStatusBar(target) { return target }
      if attempt < 7 { app.swipeUp() } else { app.swipeDown() }
      if !target.exists { _ = target.waitForExistence(timeout: 1) }
    }
    XCTFail("No visible element \(id). Error: \(errorCode() ?? "none").", file: file, line: line)
    return target
  }

  /// True if the element is above the status bar at the bottom of the screen. An
  /// element under the status bar is hittable for XCUITest, but a tap does not get to it.
  func aboveStatusBar(_ target: XCUIElement) -> Bool {
    let bar = element("session.state")
    guard bar.exists else { return true }
    return target.frame.maxY < bar.frame.minY - 8
  }

  /// Taps the element, then waits until the app has no action in progress.
  func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
    visible(id, file: file, line: line).tap()
    waitForIdle(file: file, line: line)
  }

  func waitForIdle(timeout: TimeInterval = 60, file: StaticString = #filePath, line: UInt = #line) {
    let predicate = NSPredicate(format: "label == %@", "idle")
    let idle = expectation(for: predicate, evaluatedWith: element("busy"))
    XCTAssertEqual(
      XCTWaiter().wait(for: [idle], timeout: timeout), .completed, "The app is busy.", file: file, line: line)
  }

  func type(_ id: String, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
    let field = visible(id, file: file, line: line)
    field.tap()
    let current = field.value as? String ?? ""
    if !current.isEmpty && current != field.placeholderValue {
      field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
    }
    field.typeText(text)
    // The keyboard of the simulator can add a suggestion at the end, for example the
    // domain of an address that it knows. Remove the added characters.
    if let value = field.value as? String, value.hasPrefix(text), value.dropFirst(text.count).hasPrefix("@") {
      field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count - text.count))
    }
    XCTAssertEqual(
      field.value as? String, text, "The field \(id) has a different value.", file: file, line: line)
    // Close the keyboard: it can cover the buttons of the step.
    let done = app.buttons["keyboard.done"].firstMatch
    if done.exists { done.tap() }
  }

  func label(_ id: String) -> String? {
    let target = element(id)
    return target.exists ? target.label : nil
  }

  func errorCode() -> String? { label("error.code") }

  /// Waits for the step of the flow.
  func waitForStep(
    _ name: String, timeout: TimeInterval = 30, file: StaticString = #filePath, line: UInt = #line
  ) {
    let predicate = NSPredicate(format: "label == %@", name)
    let found = expectation(for: predicate, evaluatedWith: element("step"))
    let result = XCTWaiter().wait(for: [found], timeout: timeout)
    XCTAssertEqual(
      result, .completed,
      "The step is \(label("step") ?? "none"), not \(name). Error: \(errorCode() ?? "none").", file: file,
      line: line)
  }

  /// Waits for the status text of the home screen.
  func waitForStatus(
    _ status: String, timeout: TimeInterval = 30, file: StaticString = #filePath, line: UInt = #line
  ) {
    let predicate = NSPredicate(format: "label == %@", status)
    let found = expectation(for: predicate, evaluatedWith: element("status"))
    let result = XCTWaiter().wait(for: [found], timeout: timeout)
    XCTAssertEqual(
      result, .completed,
      "The status is \(label("status") ?? "none"), not \(status). Error: \(errorCode() ?? "none").",
      file: file,
      line: line)
  }

  /// Sends the identifier with an email code, and the code from Mailpit.
  func emailCodeSteps(email: String, file: StaticString = #filePath, line: UInt = #line) throws {
    waitForStep("identifier", file: file, line: line)
    type("input.identifier", email, file: file, line: line)
    tap("button.method.email_code", file: file, line: line)
    try enterEmailCode(email: email, file: file, line: line)
  }

  /// Enters the next email code in the step `code`.
  func enterEmailCode(email: String, file: StaticString = #filePath, line: UInt = #line) throws {
    waitForStep("code", file: file, line: line)
    type("input.code", try mailpit.code(for: email), file: file, line: line)
    tap("button.action.submit", file: file, line: line)
  }

  /// Signs up a new identity with an email code, and skips the passkey offer.
  func signUp(email: String, file: StaticString = #filePath, line: UInt = #line) throws {
    tap("start.sign_in", file: file, line: line)
    try emailCodeSteps(email: email, file: file, line: line)
    waitForStep("passkey_enroll", file: file, line: line)
    tap("button.action.skip", file: file, line: line)
    waitForStatus("result:authorization_code", file: file, line: line)
    XCTAssertEqual(label("session.state"), "signed-in", file: file, line: line)
  }
}
