- `OathIDClient.submitPasskey(_:node:authenticator:)` does the ceremony of a `passkey`
  node and sends its result. `PlatformPasskeyAuthenticator` uses AuthenticationServices
  with the platform provider and the security key provider, also for the AutoFill of the
  identifier field. The app must have the associated domain `webcredentials:`.
- The test package `OathIDTesting` has `SoftwarePasskeyAuthenticator`, a passkey
  authenticator in software for tests, and `InMemorySecureStore`. The product `OathID`
  does not contain the test package.
