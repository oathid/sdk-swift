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
