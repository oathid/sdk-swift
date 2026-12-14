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
