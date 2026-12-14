import XCTest

/// The end-to-end test of the browser sign-in (issue #5): ASWebAuthenticationSession,
/// the account UI of the test stack, and the client cli_sample_browser that
/// scripts/e2e/stack.sh adds through the Admin API.
final class BrowserE2ETests: E2ETestCase {
  func testSignInThroughTheBrowser() throws {
    // An identity that exists: the browser sign-in then has no passkey offer.
    let email = E2E.newEmail("browser")
    try signUp(email: email)
    tap("session.sign_out")
    waitForStatus("signed_out")

    visible("start.browser").tap()
    let web = app.webViews.firstMatch
    XCTAssertTrue(web.waitForExistence(timeout: 30), "The browser did not open.")
    let field = web.textFields.firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 30), "The sign-in page has no identifier field.")
    field.tap()
    field.typeText(email)
    closeWebKeyboard()
    web.buttons["Email me a code"].firstMatch.tap()
    let codeField = web.textFields.firstMatch
    XCTAssertTrue(web.staticTexts["Code"].firstMatch.waitForExistence(timeout: 30) || codeField.exists)
    let code = try mailpit.code(for: email)
    codeField.tap()
    codeField.typeText(code)
    closeWebKeyboard()
    web.buttons["Continue"].firstMatch.tap()
    waitForStatus("browser:signed-in", timeout: 60)
    XCTAssertEqual(label("session.state"), "signed-in")
  }

  /// Closes the keyboard of the browser with its "Done" button. On iOS 26, the keyboard
  /// and its bar cover the buttons of the sign-in page, and a tap goes to the keyboard.
  private func closeWebKeyboard() {
    guard app.keyboards.count > 0 else { return }
    let done = app.buttons["Done"].firstMatch
    if done.exists && done.isHittable {
      done.tap()
    }
    _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 5)
  }
}
