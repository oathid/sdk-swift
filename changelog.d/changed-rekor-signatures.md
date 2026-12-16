- Each release also writes the cosign signature of `checksums.txt` to Rekor, the public
  transparency log of Sigstore. The release has `checksums.txt.bundle` with the proof of
  the log entry. The guide `docs/how-to/verify-signatures.md` tells how to examine the
  signature with the public key and with its log entry.
