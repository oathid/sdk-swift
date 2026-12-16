# Security policy

OathID is an identity server. A security problem in this SDK can put the accounts of
many persons at risk. Thus each report gets attention from the maintainers.

## Report a vulnerability

Do not open a public issue, a discussion or a pull request for a vulnerability.

Report each vulnerability privately through GitHub private vulnerability reporting:

1. Open [the security advisories of the repository](https://github.com/oathid/sdk-swift/security/advisories/new).
2. Write the report. Give the version or the commit, the steps to reproduce the
   problem, and its effect.
3. Submit the report. Only the maintainers can read it.

If you cannot use private vulnerability reporting, send a private message to a
maintainer in [MAINTAINERS.md](MAINTAINERS.md). In the message, tell the maintainer that
you have a security report. Do not send the details in that message.

## What occurs after a report

1. A maintainer examines the report and sends a first reply in 2 days or less. The
   reply tells you if the maintainers accept the report.
2. The maintainers prepare a correction privately. For a critical fault, the target is
   a correction in 7 days or less. They tell you the planned release date.
3. The maintainers publish a release with the correction. The changelog of the release
   gives the correction. The release notes give your name, if you want it.

Before release 1.0, the maintainers publish no security advisory and request no CVE
for a correction. The release and its changelog are the record of the correction.
From release 1.0, the maintainers also publish a GitHub security advisory and request
a CVE for each accepted vulnerability.

Do not disclose the vulnerability before the release with the correction is public.

## Safe harbor

The maintainers do not take legal action against a person who researches OathID in
good faith and obeys these rules:

- Do your research only on an installation that you own, or on an installation where
  you have permission.
- Do not read, change or delete the data of other persons. If you get access to such
  data, stop and tell the maintainers.
- Do not stop or slow a service that other persons use.
- Report the problem privately, as this policy tells, and give the maintainers the
  time to correct it before you disclose it.

A third party can take legal action against you for research that obeys these rules.
Then the maintainers tell that party that your research obeyed this policy.

## Supported versions

| Version | Supported |
|---|---|
| 0.x (developer preview) | Yes. Corrections go into the next 0.x release. |

A developer preview is not for production use.

## Scope

These items are in scope:

- The Swift package `OathID` and the test package `OathIDTesting`
- The sample app in `Examples/`, but not the public development secrets of the test
  stack

Report a problem of the server in the repository `oathid/oathid`.

The test stack uses public secrets and plain HTTP on `localhost` by design. Do not report
these.
