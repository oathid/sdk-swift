#!/bin/sh
# Tests of scripts/hooks/license-check.sh. Each case makes a temporary package
# with a local dependency, and runs the check in it. The script exits with 1 if
# a case fails. It needs swift and jq.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
failures=0
cases=0

# setup <license text of the dependency>
setup() {
  work=$(mktemp -d)
  mkdir -p "$work/app/scripts/hooks" "$work/app/.github" "$work/app/Sources/App" "$work/dep/Sources/Dep"
  cp "$here/license-check.sh" "$work/app/scripts/hooks/"
  cp "$here/../../.github/license-policy.json" "$work/app/.github/"
  cat >"$work/dep/Package.swift" <<'MANIFEST'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "Dep", products: [.library(name: "Dep", targets: ["Dep"])], targets: [.target(name: "Dep")])
MANIFEST
  echo 'public let dep = 1' >"$work/dep/Sources/Dep/Dep.swift"
  printf '%s\n' "$1" >"$work/dep/LICENSE"
  cat >"$work/app/Package.swift" <<'MANIFEST'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(
  name: "App",
  dependencies: [.package(path: "../dep")],
  targets: [.target(name: "App", dependencies: [.product(name: "Dep", package: "dep")])]
)
MANIFEST
  echo 'import Dep' >"$work/app/Sources/App/App.swift"
}

# expect <pass|fail> <name>
expect() {
  cases=$((cases + 1))
  if (cd "$work/app" && scripts/hooks/license-check.sh >"$work/out" 2>&1); then
    result=pass
  else
    result=fail
  fi
  if [ "$result" = "$1" ]; then
    echo "ok   $2"
  else
    echo "FAIL $2 (expected $1, got $result)"
    sed 's/^/     /' "$work/out"
    failures=$((failures + 1))
  fi
  rm -rf "$work"
}

setup "Permission is hereby granted, free of charge, to any person obtaining a copy"
expect pass "a dependency with the MIT license passes"

setup "Apache License
                           Version 2.0, January 2004"
expect pass "a dependency with the Apache-2.0 license passes"

setup "GNU GENERAL PUBLIC LICENSE Version 3, 29 June 2007"
expect fail "a dependency with the GPL-3.0 license fails"

setup "Mozilla Public License Version 2.0"
expect fail "a dependency with the MPL-2.0 license fails"

setup ""
rm "$work/dep/LICENSE"
expect fail "a dependency without a license file fails"

setup "Permission is hereby granted, free of charge, to any person obtaining a copy"
mkdir -p "$work/app/Examples/Sample.xcodeproj"
echo '{"pins":[{"identity":"other"}],"version":2}' >"$work/app/Examples/Sample.xcodeproj/Package.resolved"
expect fail "an example app with a remote pin fails"

echo
echo "$cases cases, $failures failures"
[ "$failures" -eq 0 ]
