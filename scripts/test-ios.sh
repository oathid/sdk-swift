#!/bin/sh
# Runs the unit tests of the package on the iOS simulator with xcodebuild.
#
#   scripts/test-ios.sh [<simulator name>]   (default: iPhone 17)
#
# The scheme is "OathID-Package" when the package has more than one product,
# else "OathID". The variable DEVELOPER_DIR selects the Xcode. The result
# bundle goes to test-results/unit-ios.xcresult.
set -eu
device=${1:-iPhone 17}
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
schemes=$(xcodebuild -list 2>/dev/null)
scheme=OathID
if printf '%s\n' "$schemes" | grep -qx '[[:space:]]*OathID-Package'; then
  scheme=OathID-Package
fi
mkdir -p test-results
rm -rf test-results/unit-ios.xcresult
set -x
xcodebuild test -scheme "$scheme" \
  -destination "platform=iOS Simulator,name=$device,OS=latest" \
  -resultBundlePath test-results/unit-ios.xcresult \
  -skipPackagePluginValidation -quiet
