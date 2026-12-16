#!/bin/sh
# Writes the tag of the current release of oathid/oathid: the newest published
# release. Before 1.0, the SDK supports only the current server release, thus the
# end-to-end tests run against that release.
#
#   scripts/e2e/server-version.sh
#
# The script reads the releases with gh (GH_TOKEN in CI). It ignores drafts and
# sorts the tags as versions.
set -eu
if [ $# -ne 0 ]; then
  echo "usage: server-version.sh" >&2
  exit 2
fi
tag=$(gh api 'repos/oathid/oathid/releases?per_page=50' --jq '.[] | select(.draft == false) | .tag_name' |
  grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -r -V | sed -n 1p)
if [ -z "$tag" ]; then
  echo "server-version: oathid/oathid has no release." >&2
  exit 1
fi
echo "$tag"
