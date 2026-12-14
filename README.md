# OathID SDK for Swift

The OathID flow SDK for iOS apps. The Swift package `OathID` signs in persons to an
[OathID](https://github.com/oathid/oathid) server from an app with its own screens.

> **Status:** in development. There is no release at this time. Do not use this package
> in production.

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

## Documentation

- [CONTRIBUTING.md](CONTRIBUTING.md) gives the rules for code, commits and pull
  requests.
- [SECURITY.md](SECURITY.md) gives the procedure to report a vulnerability.
- [CHANGELOG.md](CHANGELOG.md) gives the changes of each release.

## License

[Apache License 2.0](LICENSE).
