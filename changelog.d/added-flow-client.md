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
