# Examine the signature of a release

Swift Package Manager gets the package from the git tag `vX.Y.Z` of this repository. It
records the commit of the tag in `Package.resolved`, and it examines no signature. Each
GitHub release also has a source archive and a signed checksum file. Use them to
examine the source of a release, for example before a review or in an air gap.

The signature uses a key. It is not in the public transparency log (Rekor). Thus you can
examine it without access to the internet. The commands on this page are for cosign
v2.6.6.

## Release files

| File | Contents |
|---|---|
| `oathid-sdk-swift-X.Y.Z.tar.gz` | The source of the tag (`git archive`) |
| `checksums.txt` | The SHA-256 checksum of the source archive |
| `checksums.txt.sig` | The signature of `checksums.txt` |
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

3. Examine the signature of `checksums.txt`:

   ```bash
   cosign verify-blob --key cosign.pub --insecure-ignore-tlog=true --signature checksums.txt.sig checksums.txt
   ```

   The command writes `Verified OK`. Cosign also shows a warning about the transparency
   log. This warning is normal.

4. Examine the checksum of the source archive:

   ```bash
   shasum -a 256 -c checksums.txt
   ```

   The line shows `OK`.

If a command shows an error, do not use the files.

## Compare the archive with the tag

The archive has the files of the tag. To compare them with a clone of the repository, use
the commit of the tag:

```bash
git -C sdk-swift archive --format=tar.gz --prefix=oathid-sdk-swift-0.1.0/ v0.1.0 | shasum -a 256
```

The value is the value in `checksums.txt` when you use the same version of git. A
different version of git can give a different compression. Then compare the extracted
files.
