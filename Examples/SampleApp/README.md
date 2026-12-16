# Sample app

The sample app shows how an iOS app uses the Swift package `OathID` with its own screens.
It shows the nodes of each step of a flow, the state of the session and the session
actions. The end-to-end tests of the SDK run this app on the iOS simulator.

## Run the app

1. Start an OathID server with the issuer `http://localhost:8000` and the client
   `cli_sample`. For example, run the test stack of the current server release from the
   root of the repository. `scripts/e2e/server-version.sh current` gives the tag of that
   release. It uses the GitHub CLI (`gh`).

   ```bash
   scripts/e2e/stack.sh start "$(scripts/e2e/server-version.sh current)"
   ```

   ```bash
   scripts/e2e/stack.sh configure
   ```

2. Open `SampleApp.xcodeproj` in Xcode, and run the scheme `SampleApp` on an iOS
   simulator.
3. Sign in with an email address. Mailpit at <http://127.0.0.1:8025> shows the email
   with the code.
4. Stop the test stack:

   ```bash
   scripts/e2e/stack.sh stop
   ```

The launch environment of the app can change the configuration:

| Variable | Default | Function |
|---|---|---|
| `OATHID_ISSUER` | `http://localhost:8000` | The issuer URL of the tenant |
| `OATHID_CLIENT_ID` | `cli_sample` | The client ID. The client must have the first-party flag. |
| `OATHID_STORE_SERVICE` | `dev.oathid.sample` | The Keychain service of the tokens and the flows |
| `OATHID_LOCALE` | `en` | The locale of the flows |
| `OATHID_SOFTWARE_PASSKEYS` | not set | `1` uses the software authenticator of `OathIDTesting` in place of the platform authenticator |

The sample app adds the product `OathIDTesting` for the end-to-end tests only, because
the simulator cannot do a true passkey ceremony in CI. An app for persons adds only the
product `OathID`. For a passkey on a device, the app must have the associated domain
`webcredentials:<relying party ID>`, and that domain must have the file
`apple-app-site-association`.

## Tests

| Target | Contents |
|---|---|
| `SampleAppTests` | The Keychain store of the SDK in an app. The Keychain operates only with the entitlements of an app. |
| `SampleAppUITests` | The end-to-end tests of each flow against the test stack. They read the email codes from Mailpit. |

Run the two test targets from the root of the repository:

```bash
scripts/e2e/test-app.sh
```

## Project file

XcodeGen (MIT) makes `SampleApp.xcodeproj` from `project.yml`. After a change of
`project.yml`, run `xcodegen generate` in this folder, and commit the two files together.
