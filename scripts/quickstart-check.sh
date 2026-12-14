#!/bin/sh
# CI: the quickstart of README.md builds (product qualities, quickstart gate). The
# script copies the Swift code between "<!-- quickstart:begin -->" and
# "<!-- quickstart:end -->" into a new package that depends on this checkout, and
# builds it for the iOS simulator. The variable DEVELOPER_DIR selects the Xcode.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/Sources/Quickstart"
awk '
  /<!-- quickstart:begin -->/ { on = 1; next }
  /<!-- quickstart:end -->/ { on = 0 }
  on && /^```/ { next }
  on { print }
' "$root/README.md" >"$work/Sources/Quickstart/Quickstart.swift"
if ! grep -q 'OathIDClient' "$work/Sources/Quickstart/Quickstart.swift"; then
  echo "quickstart-check: README.md has no quickstart code between the markers." >&2
  exit 1
fi
cat >"$work/Package.swift" <<MANIFEST
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Quickstart",
  platforms: [.iOS(.v16)],
  products: [.library(name: "Quickstart", targets: ["Quickstart"])],
  dependencies: [.package(path: "$root")],
  targets: [.target(name: "Quickstart", dependencies: [.product(name: "OathID", package: "$(basename "$root")")])],
  swiftLanguageModes: [.v6]
)
MANIFEST
cd "$work"
xcodebuild build -scheme Quickstart -destination 'generic/platform=iOS Simulator' -quiet \
  -derivedDataPath "$work/.build/xcode" SWIFT_TREAT_WARNINGS_AS_ERRORS=YES
echo "quickstart-check: the quickstart of README.md builds for iOS."
