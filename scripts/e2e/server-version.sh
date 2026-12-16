#!/bin/sh
# Writes the tag of the server release of the end-to-end tests: the ref of the
# contract copy in openapi/SOURCE. Before 1.0, the SDK supports only the server
# release of its contract. A new server release changes the server of the tests
# only in the pull request that copies its contract.
#
#   scripts/e2e/server-version.sh
set -eu
if [ $# -ne 0 ]; then
  echo "usage: server-version.sh" >&2
  exit 2
fi
source_file="$(cd "$(dirname "$0")/../.." && pwd)/openapi/SOURCE"
if [ ! -f "$source_file" ]; then
  echo "server-version: openapi/SOURCE does not exist." >&2
  exit 1
fi
tag=$(sed -n 's/^ref:[[:space:]]*//p' "$source_file" | head -n 1)
# A release tag: vX.Y.Z, or vX.Y.Z-<pre-release> (SemVer 2.0.0).
if ! printf '%s\n' "$tag" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'; then
  echo "server-version: the ref in openapi/SOURCE is not a release tag: '$tag'." >&2
  exit 1
fi
echo "$tag"
