#!/bin/sh
# Writes the tag of a published release of oathid/oathid (SDK plan, section 5.3:
# the end-to-end tests run against the current and the previous server release).
#
#   scripts/e2e/server-version.sh current     the newest release
#   scripts/e2e/server-version.sh previous    the release before it
#
# The script reads the releases with gh (GH_TOKEN in CI). It ignores drafts and
# sorts the tags as versions.
set -eu
which=${1:?usage: server-version.sh current|previous}
tags=$(gh api 'repos/oathid/oathid/releases?per_page=50' --jq '.[] | select(.draft == false) | .tag_name' |
  grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -r -V)
case "$which" in
  current) tag=$(printf '%s\n' "$tags" | sed -n 1p) ;;
  previous) tag=$(printf '%s\n' "$tags" | sed -n 2p) ;;
  *)
    echo "usage: server-version.sh current|previous" >&2
    exit 2
    ;;
esac
if [ -z "$tag" ]; then
  echo "server-version: oathid/oathid has no $which release." >&2
  exit 1
fi
echo "$tag"
