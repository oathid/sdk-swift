import XCTest

/// The end-to-end tests of passkeys with the software authenticator of OathIDTesting
/// (issue #4, decision D-9). The simulator has no true passkey ceremony in CI.
final class PasskeyE2ETests: E2ETestCase {
  override func setUpWithError() throws {
    continueAfterFailure = false
    app = XCUIApplication()
    launchWithSoftwarePasskeys()
  }

  private func launchWithSoftwarePasskeys() {
    app = XCUIApplication()
    app.launchEnvironment["OATHID_ISSUER"] = E2E.issuer
    app.launchEnvironment["OATHID_STORE_SERVICE"] = storeService
    app.launchEnvironment["OATHID_SOFTWARE_PASSKEYS"] = "1"
    app.launch()
    XCTAssertTrue(element("session.state").waitForExistence(timeout: 30), "The app did not start.")
    waitForIdle()
  }

  /// Registration with a passkey at the step `passkey_enroll`, then a sign-in with the
  /// passkey only. A passkey with user verification gives `urn:oathid:aal2`.
  func testRegisterAndSignInWithAPasskey() throws {
    let email = E2E.newEmail("passkey")
    tap("start.sign_in")
    try emailCodeSteps(email: email)
    waitForStep("passkey_enroll")
    tap("passkey.passkey")
    waitForStatus("result:authorization_code")
    XCTAssertEqual(label("session.state"), "signed-in")
    tap("session.sign_out")
    waitForStatus("signed_out")

    tap("start.sign_in")
    waitForStep("identifier")
    tap("passkey.passkey")
    waitForStatus("result:authorization_code")
    XCTAssertEqual(label("session.state"), "signed-in")
    XCTAssertEqual(label("session.acr"), "urn:oathid:aal2")
  }
}
