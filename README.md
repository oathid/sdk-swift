# OathID SDK for Swift

The OathID flow SDK for iOS apps. The Swift package `OathID` signs in persons to an
[OathID](https://github.com/oathid/oathid) server from an app with its own screens.

> **Status:** developer preview (0.x). Do not use this package in production.

## Contents

- The flow client of the Flow API in native mode: start, read, submit and cancel a
  flow, with PKCE S256.
- The session: the token request, the token store in the Keychain, the refresh and the
  sign-out.
- Passkeys through AuthenticationServices.
- The sign-in in the system browser with `ASWebAuthenticationSession` (RFC 8252).
- The step-up for the challenge of RFC 9470.
- Typed errors with a stable `code` and the trace ID of the server.

The SDK contains no UI components. The app shows its own screens.

## Requirements

| Item | Minimum |
|---|---|
| iOS | 16 |
| Xcode | 26 |
| Swift | 6.2 |

The package uses Apple frameworks only. It has no package dependencies. The package also
builds on macOS 13 or a more recent version for the unit tests. macOS is not a supported platform in
this release.

## Install

The package is available through Swift Package Manager from the git tags of this
repository. In Xcode, select **File > Add Package Dependencies**, and type the URL of this
repository. In a `Package.swift` file, add this dependency:

```swift
.package(url: "https://github.com/oathid/sdk-swift.git", from: "0.1.0")
```

Then add the product `OathID` to your target:

```swift
.product(name: "OathID", package: "sdk-swift")
```

## Quickstart

1. Add the package (see "Install").
2. Get a client ID from the administrator of the OathID tenant. A flow in native mode
   must have a client with the first-party flag. Add the scope `offline_access` to get a
   refresh token.
3. Start a flow.
4. Show the nodes of each step with the screens of your app, and send the values of the
   step.

<!-- quickstart:begin -->
```swift
import Foundation
import OathID

let oathid = OathIDClient(
  configuration: OathIDConfiguration(
    issuer: URL(string: "https://login.example.com")!,
    clientID: "cli_app",
    scopes: ["openid", "email", "offline_access"]))

/// Signs in with an email code. `askForCode` shows the screen of the app for the code.
func signIn(email: String, askForCode: () async -> String) async throws -> Bool {
  var flow = try await oathid.start(.signIn)
  flow = try await oathid.submit(flow, values: ["identifier": .string(email), "method": "email_code"])
  while let step = flow.step {
    if flow.hasErrors {
      // Show the messages of the nodes. Use the message keys, not the texts.
      return false
    }
    switch step.name {
    case "code":
      let code = await askForCode()
      flow = try await oathid.submit(flow, values: ["code": .string(code), "action": "submit"])
    case "passkey_enroll":
      flow = try await oathid.submit(flow, values: ["action": "skip"])
    default:
      // Show the nodes of the other steps, for example `second_factor`.
      return false
    }
  }
  // The result `authorization_code`: the SDK got the tokens, and keeps them in the Keychain.
  return await oathid.session.isSignedIn
}

/// Calls an API of your enterprise with the access token. The SDK refreshes the token.
func loadOrders() async throws -> Data {
  let request = URLRequest(url: URL(string: "https://api.example.com/orders")!)
  do {
    return try await oathid.session.send(request).0
  } catch let error as StepUpRequiredError {
    // The API wants a higher authentication level (RFC 9470). Show the step-up flow.
    _ = try await oathid.stepUp(for: error)
    throw error
  }
}
```
<!-- quickstart:end -->

After a restart of the app, call `try await oathid.resume(.signIn)` to continue a flow,
for example while the person reads the email with the code. The sample app in
`Examples/SampleApp` shows each node type and each flow type.

## Documentation

- [CONTRIBUTING.md](CONTRIBUTING.md) gives the rules for code, commits and pull
  requests.
- [SECURITY.md](SECURITY.md) gives the procedure to report a vulnerability.
- [CHANGELOG.md](CHANGELOG.md) gives the changes of each release.
- [Examine the signature of a release](docs/how-to/verify-signatures.md) gives the
  commands to examine the signed checksums of a release.

## License

[Apache License 2.0](LICENSE).
