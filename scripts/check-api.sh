#!/bin/sh
# CI: openapi/ is an exact copy of the contract at the commit of
# openapi/SOURCE (SDK plan, section 5.1). The script fetches that commit of
# oathid/oathid and compares the files. A change by hand in openapi/ fails.
#
#   scripts/check-api.sh
#
# The variable OATHID_REPOSITORY gives a different source repository
# (default: https://github.com/oathid/oathid.git).
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
source_repo=${OATHID_REPOSITORY:-https://github.com/oathid/oathid.git}
source_file="$root/openapi/SOURCE"
if [ ! -f "$source_file" ]; then
  echo "check-api: openapi/SOURCE does not exist. Run scripts/sync-api.sh." >&2
  exit 1
fi
commit=$(sed -n 's/^commit: \([0-9a-f]\{40\}\)$/\1/p' "$source_file")
paths=$(sed -n 's/^paths: //p' "$source_file")
if [ -z "$commit" ] || [ -z "$paths" ]; then
  echo "check-api: openapi/SOURCE has no line 'commit: <40 hex digits>' or no line 'paths: ...'." >&2
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git init -q "$work/oathid"
git -C "$work/oathid" fetch -q --depth 1 "$source_repo" "$commit"
git -C "$work/oathid" checkout -q FETCH_HEAD

# The expected copy, in the layout of openapi/.
mkdir -p "$work/expected"
cp "$work/oathid/api/openapi/"*.yaml "$work/expected/"
case " $paths " in
  *" api/vectors "*) cp -R "$work/oathid/api/vectors" "$work/expected/vectors" ;;
esac
cp "$source_file" "$work/expected/SOURCE"

if ! diff -r "$work/expected" "$root/openapi" >"$work/diff"; then
  echo "check-api: openapi/ is not the contract of oathid/oathid $commit. Run scripts/sync-api.sh, and do not change openapi/ by hand." >&2
  head -n 40 "$work/diff" >&2
  exit 1
fi
echo "check-api: openapi/ agrees with oathid/oathid $commit."
