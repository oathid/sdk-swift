# Contributing to the OathID SDK for Swift

Thank you for your contribution. This page gives the rules for code, commits,
documentation and pull requests in the repository `oathid/sdk-swift`.

All persons in the project obey the [code of conduct](CODE_OF_CONDUCT.md). To report a
security problem, do not open an issue. Read [SECURITY.md](SECURITY.md).

## Repositories

This repository holds the Swift package `OathID`, the test package `OathIDTesting` and
the sample app. The server and the OpenAPI documents are in the repository
`oathid/oathid`. `openapi/` holds a copy of the contract, and `openapi/SOURCE` gives
the server release and the commit of the copy. A change of the API must have two
commits: the contract in `oathid/oathid`, then the copy and the SDK change here.

## Design documents

The design documents of the project are never tracked in git. These documents include
the architecture, the API design, the roadmap and the decision records. The
maintainers keep them outside the repositories. Do not add a design document to a
commit. The `.gitignore` file excludes the `.docs/` folder, and the `pre-commit` hook
stops a commit that contains it.

## Development environment

1. Install Xcode 26 or a more recent version.
2. Install [lefthook](https://github.com/evilmartians/lefthook) (MIT), for example with
   `brew install lefthook`. Then install the git hooks:

   ```bash
   lefthook install
   ```

3. Optional: install [gitleaks](https://github.com/gitleaks/gitleaks). The pre-commit
   hook then scans the staged changes for secrets.

| Command | Function |
|---|---|
| `swift build` | Builds the package on the host |
| `swift test` | Runs the unit tests on the host |
| `scripts/test-ios.sh` | Runs the unit tests on the iOS simulator |
| `swift format -i -r Sources Tests` | Formats the Swift files with `.swift-format` |
| `scripts/hooks/license-check.sh` | Examines the licenses of the dependencies |
| `scripts/sync-api.sh [<ref>]` | Copies the contract of `oathid/oathid` into `openapi/` |
| `scripts/check-api.sh` | Examines that `openapi/` agrees with `openapi/SOURCE` |
| `scripts/e2e/stack.sh start <version>` | Starts the test stack: an oathid release, PostgreSQL 17 and Mailpit |
| `scripts/e2e/stack.sh configure` | Sets the risk policy and the WebAuthn origins of the test tenant |
| `scripts/e2e/test-app.sh` | Runs the tests of the sample app on the iOS simulator, also the end-to-end tests |
| `scripts/e2e/stack.sh stop` | Stops the test stack |
| `scripts/quickstart-check.sh` | Builds the quickstart of `README.md` for iOS |

The test stack operates without Docker. On a computer with Docker, `E2E_POSTGRES=docker`
starts PostgreSQL in a container with its data on tmpfs.

## Code rules

- Swift 6 language mode, with strict concurrency checks.
- Apple frameworks only: Foundation, Security, CryptoKit and AuthenticationServices. A
  new dependency must have the license Apache-2.0, MIT, BSD or ISC. The license check in
  CI enforces this rule (`.github/license-policy.json`).
- The SDK contains no UI. The app shows its own screens.
- An error has a stable `code`. The logic of the SDK and of the apps uses the code,
  never an English text.
- The logs contain no personal data, no codes and no tokens.
- Each public type and function has a documentation comment.

## Git hooks

lefthook runs these hooks (`lefthook.yml`):

| Hook | Checks |
|---|---|
| `pre-commit` | No design documents, swift-format, secret scan |
| `commit-msg` | Conventional Commits and the DCO sign-off |
| `pre-push` | Build and unit tests on the host, license check, changelog fragments |

CI runs the same checks again, because a person can skip a hook. CI also runs the unit
tests on the iOS simulator with Xcode 26.6 and Xcode 27.2. The end-to-end tests run the
sample app against the server release of the contract copy (the `ref` in
`openapi/SOURCE`), with the two Xcode versions. Before 1.0, the SDK supports only that
server release. A failure stops the release. A change of documents only does not run
the macOS jobs: each file is a Markdown file (but not `README.md` at the root, which has
the quickstart), or a file in `docs/` or `.github/ISSUE_TEMPLATE/`.

## Developer Certificate of Origin (DCO)

Each commit must have a DCO sign-off. With the sign-off, you certify that you have the
right to submit the change with the license of the project. The full text is at
[developercertificate.org](https://developercertificate.org/). The project does not use
a contributor license agreement (CLA).

```bash
git commit -s -m "feat(flow): add the verification flow"
```

## Commit messages

Commit messages obey [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/).
The types are `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`,
`ci`, `chore` and `revert`. A breaking change has `!` after the type, or a
`BREAKING CHANGE:` footer.

## Releases

Each push to `main` starts a release after CI passes. The next version comes from the
Conventional Commits since the last tag:

| Commits | Before 1.0 | From 1.0 |
|---|---|---|
| A breaking change | Next minor version | Next major version |
| `feat` | Next minor version | Next minor version |
| `fix` or `perf` | Next patch version | Next patch version |
| Other types | No release | No release |

The tag `vX.Y.Z` is the release. Swift Package Manager reads the tag. The GitHub release
has the source archive, `checksums.txt`, its cosign signature and the bundle of the
signature. Cosign writes the signature to the transparency log Rekor.

## Changelog

`CHANGELOG.md` obeys [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/). Do
not edit `CHANGELOG.md` for a change. Add a fragment in `changelog.d/`. Write the entries
for the people who use the SDK, not as a copy of the commit messages.

- Each `feat`, `fix` or `perf` commit, and each breaking change, must have a fragment in
  `changelog.d/`, in the same push or pull request.
- The name of a fragment is `<section>-<slug>.md`, for example
  `changelog.d/added-flow-client.md`. The section is `added`, `changed`, `deprecated`,
  `removed`, `fixed` or `security`.
- The text of a fragment is one or more Markdown list items. Read
  [`changelog.d/README.md`](changelog.d/README.md).
- The `pre-push` hook and CI run `scripts/release/changelog.sh check`. The check stops
  the push or the build if a fragment is missing or incorrect, or if a change edits a
  released section of `CHANGELOG.md`. It also stops them if the section
  `## [Unreleased]` of `CHANGELOG.md` has an entry.

## Pull requests

- Each change goes through a pull request. The branch `main` accepts merge commits only.
- CI must pass. A maintainer reviews each pull request.
- A change of `.github/workflows/` must have a review, because the release workflow
  holds a deploy key.

## Documentation

The prose of the documentation, the comments and the commit messages obeys
[ASD-STE100 Simplified Technical English](https://www.asd-ste100.org/). Write short
sentences with approved words and the active voice. Put one instruction in each
sentence.
