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
    // Return submits the form with its first submit button: "Email me a code" on this
    // step (the passkey button has the type "button"). On iOS 26, the keyboard and its
    // bar can cover the buttons of the page, and the accessibility tree does not always
    // show the keyboard. Thus a tap on a button can go to the keyboard bar.
    field.tap()
    field.typeText(email + "\n")
    XCTAssertTrue(
      web.staticTexts["Code"].firstMatch.waitForExistence(timeout: 30), "The code step did not appear.")
    let code = try mailpit.code(for: email)
    let codeField = web.textFields.firstMatch
    codeField.tap()
    // Return uses the first submit button. The account UI puts "Continue" before
    // "Send a new code", thus Return sends the code.
    codeField.typeText(code + "\n")
    waitForStatus("browser:signed-in", timeout: 60)
    XCTAssertEqual(label("session.state"), "signed-in")
  }
}
