#!/bin/sh
# CI: an app that uses the SDK does not get the test package (issue #4). The product
# OathID has only the target OathID, and the target OathID does not depend on
# OathIDTesting. The script needs swift and jq.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
description=$(swift package describe --type json)
targets=$(printf '%s' "$description" | jq -c '[.products[] | select(.name == "OathID") | .targets[]]')
if [ "$targets" != '["OathID"]' ]; then
  echo "check-products: the product OathID has the targets $targets, not only OathID." >&2
  exit 1
fi
dependencies=$(printf '%s' "$description" | jq -c '[.targets[] | select(.name == "OathID") | (.target_dependencies // [])[]]')
if [ "$dependencies" != '[]' ]; then
  echo "check-products: the target OathID depends on $dependencies. It must depend on no other target." >&2
  exit 1
fi
echo "check-products: the product OathID has only the target OathID, without OathIDTesting."
