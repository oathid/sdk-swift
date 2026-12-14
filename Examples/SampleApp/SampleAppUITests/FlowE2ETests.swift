import XCTest

/// The end-to-end tests of the flows of native mode against an oathid server (issue #7).
/// scripts/e2e/stack.sh starts the server, PostgreSQL and Mailpit.
final class FlowE2ETests: E2ETestCase {
  /// `sign_in` with a new email address: the registration through the identifier step.
  func testSignUpWithAnEmailCode() throws {
    try signUp(email: E2E.newEmail("signup"))
    XCTAssertEqual(label("session.acr"), "urn:oathid:aal1")
    XCTAssertTrue(label("session.subject")?.hasPrefix("idn_") == true)
  }

  /// The session endpoints, the refresh and the sign-out. A second sign-in of the same
  /// identity, then the sign-out removes the tokens.
  func testSessionActionsAndSignOut() throws {
    let email = E2E.newEmail("session")
    try signUp(email: email)
    tap("session.read")
    waitForStatus("session:urn:oathid:aal1")
    tap("session.refresh")
    waitForStatus("refreshed")
    tap("session.list")
    waitForStatus("sessions:1")
    tap("session.sign_out")
    waitForStatus("signed_out")
    XCTAssertEqual(label("session.state"), "signed-out")

    tap("start.sign_in")
    try emailCodeSteps(email: email)
    waitForStatus("result:authorization_code")
    XCTAssertEqual(label("session.state"), "signed-in")
    tap("session.list")
    waitForStatus("sessions:1")

    // The sign-out survives a restart: the Keychain has no tokens.
    tap("session.sign_out")
    waitForStatus("signed_out")
    app.terminate()
    launch()
    XCTAssertEqual(label("session.state"), "signed-out")
  }

  /// A flow continues after a restart of the app, with the flow token in the Keychain.
  func testFlowContinuesAfterARestartOfTheApp() throws {
    let email = E2E.newEmail("restart")
    tap("start.sign_in")
    waitForStep("identifier")
    type("input.identifier", email)
    tap("button.method.email_code")
    waitForStep("code")
    app.terminate()

    launch()
    waitForStatus("resumed:sign_in")
    try enterEmailCode(email: email)
    waitForStep("passkey_enroll")
    tap("button.action.skip")
    waitForStatus("result:authorization_code")
    XCTAssertEqual(label("session.state"), "signed-in")
  }

  /// The tokens stay in the Keychain after a restart of the app.
  func testSessionSurvivesARestartOfTheApp() throws {
    try signUp(email: E2E.newEmail("keep"))
    let subject = label("session.subject")
    app.terminate()
    launch()
    XCTAssertEqual(label("session.state"), "signed-in")
    XCTAssertEqual(label("session.subject"), subject)
    tap("session.read")
    waitForStatus("session:urn:oathid:aal1")
  }

  /// The `registration` flow.
  func testRegistrationFlow() throws {
    let email = E2E.newEmail("registration")
    tap("start.registration")
    try emailCodeSteps(email: email)
    waitForStep("passkey_enroll")
    tap("button.action.skip")
    waitForStatus("result:authorization_code")
    XCTAssertEqual(label("session.state"), "signed-in")
  }

  /// The `verification` flow: the result is a redirect, and it makes no session.
  func testVerificationFlow() throws {
    let email = E2E.newEmail("verification")
    try signUp(email: email)
    tap("session.sign_out")
    waitForStatus("signed_out")
    tap("start.verification")
    try emailCodeSteps(email: email)
    waitForStatus("result:redirect")
    XCTAssertEqual(label("session.state"), "signed-out")
  }

  /// The `recovery` flow with an email code.
  func testRecoveryFlow() throws {
    let email = E2E.newEmail("recovery")
    try signUp(email: email)
    tap("session.sign_out")
    waitForStatus("signed_out")
    tap("start.recovery")
    try emailCodeSteps(email: email)
    waitForStep("passkey_enroll")
    tap("button.action.skip")
    waitForStatus("result:authorization_code")
    XCTAssertEqual(label("session.state"), "signed-in")
  }

  /// An incorrect code gives the flow again, with the message of the node.
  func testIncorrectCodeShowsTheMessage() throws {
    let email = E2E.newEmail("badcode")
    tap("start.sign_in")
    waitForStep("identifier")
    type("input.identifier", email)
    tap("button.method.email_code")
    waitForStep("code")
    type("input.code", "000000")
    tap("button.action.submit")
    XCTAssertTrue(visible("message.error.code_invalid").exists)
    XCTAssertEqual(label("step"), "code")
  }

  /// The `settings` flow adds an authenticator app. Then a `step_up` flow with
  /// `acr_values=urn:oathid:aal2` gives tokens with that level (issue #6): AAL2 needs two
  /// methods, the TOTP code and an email code.
  func testSettingsAddTotpThenStepUpToAAL2() throws {
    let email = E2E.newEmail("stepup")
    try signUp(email: email)

    tap("start.settings")
    waitForStep("settings")
    tap("button.action.add_totp")
    waitForStep("totp_enroll")
    let secret = try XCTUnwrap(label("image.totp_qr.value"))
    let enrollStep = TOTP.step()
    type("input.totp_code", try TOTP.code(secret: secret))
    tap("button.action.submit")
    waitForStep("recovery_codes")
    XCTAssertTrue(visible("text.recovery_codes.values").exists)
    tap("button.action.done")
    waitForStep("settings")
    tap("button.action.done")
    waitForStatus("result:redirect")

    // The server keeps the time step of the enrollment as used: wait for the next one.
    while TOTP.step() <= enrollStep {
      Thread.sleep(forTimeInterval: 1)
    }
    tap("start.step_up")
    waitForStep("step_up")
    type("input.totp_code", try TOTP.code(secret: secret))
    tap("button.method.totp")
    waitForStep("step_up")
    tap("button.method.email_code")
    try enterEmailCode(email: email)
    waitForStatus("result:authorization_code")
    XCTAssertEqual(label("session.acr"), "urn:oathid:aal2")
    tap("session.read")
    waitForStatus("session:urn:oathid:aal2")
  }
}
