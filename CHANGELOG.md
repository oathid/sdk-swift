# Changelog

This file gives all notable changes of the OathID SDK for Swift: the Swift package
`OathID` and the test package `OathIDTesting`.

The format obeys [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/). The
versions obey [Semantic Versioning 2.0.0](https://semver.org/spec/v2.0.0.html). Each
`feat`, `fix` or `perf` commit, and each breaking change, adds a fragment in
`changelog.d/`. The release workflow moves the fragments to the new version.

## [Unreleased]

## [0.2.0] - 2026-12-17

### Changed

- Breaking: the SDK does not decode a flow object without the member `mode`. Then the
  call gives `DecodingError`. The contract makes `mode` necessary. Before this change,
  the SDK used `native` when the flow object did not have `mode`.
- Each release also writes the cosign signature of `checksums.txt` to Rekor, the public
  transparency log of Sigstore. The release has `checksums.txt.bundle` with the proof of
  the log entry. The guide `docs/how-to/verify-signatures.md` tells how to examine the
  signature with the public key and with its log entry.

## [0.1.0] - 2026-12-14

### Added

- `OathIDClient.signInWithBrowser(options:session:)` signs in through the authorize
  endpoint in the system browser (RFC 8252), with PKCE, `state` and `nonce`.
  `SystemWebAuthenticationSession` uses `ASWebAuthenticationSession` with a private-use
  scheme, or with a claimed `https` redirect URI from iOS 17.4. The tokens go to the same
  store and the same refresh as the tokens of a flow.
- The unit tests run all contract vectors of oathid/oathid (`api/vectors/`). `openapi/`
  has the contract and the vectors of the same server release.
- Each error has the code of the response (`http_<status>` for a response without a
  code) and its HTTP status. `SessionEndedError.code` is the code of the server, for
  example `invalid_grant` or `unauthenticated`. The token endpoint gives
  `SessionEndedError` for `invalid_grant` also for an authorization code.
- A `settings` flow starts without PKCE, and a `verification` flow without `state`,
  `nonce` and scope. The `Accept` header is `application/json`. The parse of the
  step-up challenge accepts a value without quotes, for example
  `acr_values=urn:oathid:aal2`.
- `OathIDClient` starts, reads, submits and cancels the flows of native mode: `sign_in`,
  `registration`, `verification`, `recovery`, `settings` and `step_up`. Each start has a
  new PKCE pair (S256), `state` and `nonce`. Each request sends `traceparent`, and the
  start sends the preferred language of the device in `locale`.
- The flow token and the PKCE verifier stay in the Keychain while the flow is active.
  `resume(_:)` continues a flow after a restart of the app.
- The SDK keeps unknown fields, node types, result types and enum values, and gives the
  JSON of the server without secrets in `Flow.json` for bridges.
- Typed errors with a stable `code` and the trace ID: `StepMismatchError`,
  `FlowExpiredError`, `RateLimitedError`, `EmailCodeLockedError`,
  `ReauthenticationRequiredError`, `SessionEndedError`, `StepUpRequiredError`,
  `NetworkError`, `PasskeyError`, `ProblemError` and `ClientError`.
- The logs contain no personal data, no codes and no tokens. `LogSink` receives the log
  events.
- `OathIDClient.submitPasskey(_:node:authenticator:)` does the ceremony of a `passkey`
  node and sends its result. `PlatformPasskeyAuthenticator` uses AuthenticationServices
  with the platform provider and the security key provider, also for the AutoFill of the
  identifier field. The app must have the associated domain `webcredentials:`.
- The test package `OathIDTesting` has `SoftwarePasskeyAuthenticator`, a passkey
  authenticator in software for tests, and `InMemorySecureStore`. The product `OathID`
  does not contain the test package.
- The sample app in `Examples/SampleApp` shows each node type and runs each flow type of
  native mode with its own SwiftUI screens. The quickstart in `README.md` gives the
  sign-in with an email code and the call of an API with the access token.
- `Session` gets the tokens for the authorization code of a flow, and compares `state`,
  `nonce`, `iss`, `aud` and `exp`. It keeps the tokens in the Keychain with the
  accessibility `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`.
- The refresh runs one at a time, and writes the new refresh token to the store before
  the app gets the new access token. After `401`, the SDK refreshes the token and sends
  the request one more time. After `invalid_grant`, it removes the tokens and throws
  `SessionEndedError`.
- `Session` reads the current session, lists and revokes the sessions, exports the data
  and signs out. The sign-out also revokes the refresh token (RFC 7009), and removes the
  tokens also when the server is not available.
- `Session.send(_:)` sends a request to an API with the access token, and throws
  `StepUpRequiredError` for the challenge of RFC 9470. `OathIDClient.stepUp(for:)`
  starts the `step_up` flow with the `acr_values` and the `max_age` of the challenge.
- The SDK sends an authorization code one time only, also after a stop of the app during
  the token request. After a sign-out during a refresh, the store has no tokens. The
  transport refuses HTTP redirects, thus no redirect sends a token to a different host.
- The `settings` and `step_up` flows send the access token of the session on each request
  of the flow. After `401`, the SDK refreshes the token and sends the request again.

[Unreleased]: https://github.com/oathid/sdk-swift/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/oathid/sdk-swift/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/oathid/sdk-swift/releases/tag/v0.1.0
