# Examine the signature of a release

Swift Package Manager gets the package from the git tag `vX.Y.Z` of this repository. It
records the commit of the tag in `Package.resolved`, and it examines no signature. Each
GitHub release also has a source archive and a signed checksum file. Use them to
examine the source of a release, for example before a review or in an air gap.

The signature uses a key. Cosign also writes the signature to Rekor, the public
transparency log of Sigstore. A log entry is a public record of a signature: it has the
signature, the public key and the SHA-256 digest of `checksums.txt`. Thus a signature
from a stolen private key also shows in the log.

- With access to the internet, examine the signature with the public key and with its
  log entry.
- Without access to the internet, examine the signature with the public key only.

A release with a log entry has the file `checksums.txt.bundle`. The earlier releases
have no log entry. The commands on this page are for cosign v2.6.6.

## Release files

| File | Contents |
|---|---|
| `oathid-sdk-swift-X.Y.Z.tar.gz` | The source of the tag (`git archive`) |
| `checksums.txt` | The SHA-256 checksum of the source archive |
| `checksums.txt.sig` | The signature of `checksums.txt` |
| `checksums.txt.bundle` | The signature of `checksums.txt` and the proof of its log entry in Rekor |
| `cosign.pub` | The public key |

## Get the public key

Get `cosign.pub` one time from a source that you know is correct. Keep this copy. The
reference copy is the file `deploy/cosign.pub` in this repository. The repositories
`oathid/oathid` and `oathid/sdk-node` use the same key.

For each release, compare the `cosign.pub` of the release with your copy:

```bash
cmp cosign.pub /path/to/trusted/cosign.pub
```

If the two files are not the same, do not use the release. Tell the maintainers about the
problem. [SECURITY.md](../../SECURITY.md) gives the procedure.

## Examine the files

1. Download the files of the release into a new folder. Replace `0.1.0` with the version
   of the release:

   ```bash
   gh release download v0.1.0 --repo oathid/sdk-swift --dir oathid-sdk-swift-0.1.0
   ```

2. Go to the folder:

   ```bash
   cd oathid-sdk-swift-0.1.0
   ```

3. Examine the signature of `checksums.txt` with its log entry:

   ```bash
   cosign verify-blob --key cosign.pub --bundle checksums.txt.bundle checksums.txt
   ```

   The command writes `Verified OK`. Cosign examines the signature with the public key
   of the project, and the log entry with the public key of Rekor. Cosign gets the
   public key of Rekor from the Sigstore TUF repository.

   Without access to the internet, or for a release without `checksums.txt.bundle`,
   examine the signature with the public key only:

   ```bash
   cosign verify-blob --key cosign.pub --insecure-ignore-tlog=true --signature checksums.txt.sig checksums.txt
   ```

   The command writes `Verified OK`. Cosign also shows a warning about the transparency
   log. This warning is normal for this command.

4. Examine the checksum of the source archive:

   ```bash
   shasum -a 256 -c checksums.txt
   ```

   The line shows `OK`.

5. Optional: read the log entry in Rekor. Get the log index:

   ```bash
   jq .rekorBundle.Payload.logIndex checksums.txt.bundle
   ```

   Open `https://search.sigstore.dev/?logIndex=<index>` in a browser. The entry has the
   public key of the project and the SHA-256 digest of `checksums.txt`.

If a command shows an error, do not use the files. The error `signature not found in
transparency log` for a release with `checksums.txt.bundle` is also a problem: tell the
maintainers.

## Compare the archive with the tag

The archive has the files of the tag. To compare them with a clone of the repository, use
the commit of the tag:

```bash
git -C sdk-swift archive --format=tar.gz --prefix=oathid-sdk-swift-0.1.0/ v0.1.0 | shasum -a 256
```

The value is the value in `checksums.txt` when you use the same version of git. A
different version of git can give a different compression. Then compare the extracted
files.
