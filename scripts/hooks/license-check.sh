#!/bin/sh
# pre-push and CI: the dependencies use only Apache-2.0, MIT, BSD or ISC
# (record 0003). .github/license-policy.json gives the allowed licenses and
# the exceptions.
#
#   scripts/hooks/license-check.sh
#
# Rules:
#   1. Each dependency of Package.swift, also each indirect dependency, has a
#      license file with an allowed license, or an exception for its identity
#      and version in the policy.
#   2. An app in Examples/ has no remote package dependency. Its
#      Package.resolved must have no pins. A remote dependency there must
#      first get a check in this script.
# The script needs swift and jq.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
policy=.github/license-policy.json
if [ ! -f "$policy" ]; then
  echo "license-check: $policy does not exist." >&2
  exit 1
fi

status=0

# Rule 2: the example apps have no remote dependencies.
resolved_files=$(find Examples -name Package.resolved -not -path '*/.build/*' 2>/dev/null || true)
for resolved in $resolved_files; do
  pins=$(jq '(.pins // .object.pins // []) | length' "$resolved")
  if [ "$pins" -ne 0 ]; then
    echo "license-check: $resolved has $pins remote package pins. An example app must use only the local package." >&2
    status=1
  fi
done

# The SPDX ID of a license text (stdin), or "unknown".
spdx() {
  text=$(tr -s '[:space:]' ' ')
  case "$text" in
    *"Apache License"*"Version 2.0"*) echo Apache-2.0 ;;
    *"Permission is hereby granted, free of charge"*) echo MIT ;;
    *"Permission to use, copy, modify, and/or distribute this software for any purpose"*) echo ISC ;;
    *"Redistribution and use in source and binary forms"*"Neither the name"*) echo BSD-3-Clause ;;
    *"Redistribution and use in source and binary forms"*) echo BSD-2-Clause ;;
    *) echo unknown ;;
  esac
}

# Rule 1: the dependencies of Package.swift.
swift package resolve >/dev/null
deps=$(swift package show-dependencies --format json |
  jq -r '[.. | objects | select(has("dependencies")) | .dependencies[]] | unique_by(.identity) | .[] | "\(.identity) \(.version) \(.path)"')
if [ -z "$deps" ]; then
  echo "license-check: Package.swift has no dependencies."
  exit "$status"
fi
list=$(mktemp)
trap 'rm -f "$list"' EXIT
printf '%s\n' "$deps" >"$list"
while read -r identity version path; do
  license_file=$(find "$path" -maxdepth 1 -type f \( -iname 'LICENSE*' -o -iname 'COPYING*' \) | head -n 1)
  license=unknown
  if [ -n "$license_file" ]; then
    license=$(spdx <"$license_file")
  fi
  if jq -e --arg l "$license" '.allowed | index($l)' "$policy" >/dev/null; then
    echo "license-check: $identity $version: $license"
    continue
  fi
  if jq -e --arg p "$identity" --arg v "$version" \
    '.exceptions[] | select(.ecosystem == "swiftpm" and .package == $p and ((.version // $v) == $v))' \
    "$policy" >/dev/null; then
    echo "license-check: $identity $version: $license (exception in $policy)"
    continue
  fi
  echo "license-check: $identity $version has the license $license. Only the licenses in $policy are permitted." >&2
  status=1
done <"$list"
exit "$status"
