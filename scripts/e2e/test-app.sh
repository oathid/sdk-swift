#!/bin/sh
# Builds the sample app and runs its tests on the iOS simulator (issue #7):
#   1. The hosted unit tests (SampleAppTests): the Keychain store in an app.
#   2. The UI tests (SampleAppUITests): each flow against the test stack of
#      scripts/e2e/stack.sh.
#
#   scripts/e2e/test-app.sh [<simulator name>]   (default: iPhone 17)
#
# The variable DEVELOPER_DIR selects the Xcode. The result bundles go to
# test-results/. A UI test that fails runs again, a maximum of E2E_ITERATIONS times in
# all (default 3): on a slow runner, XCUITest can stop with "Timed out while evaluating
# UI query". A defect of the SDK fails in each run, thus it still stops CI. The variable E2E_ONLY gives one test, for example
# SampleAppUITests/FlowE2ETests/testSignUpWithAnEmailCode.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
device=${1:-iPhone 17}
project="$root/Examples/SampleApp/SampleApp.xcodeproj"
results="$root/test-results"
derived="$results/DerivedData"
destination=$("$root/scripts/simulator.sh" "$device")
echo "test-app: $destination"
mkdir -p "$results"
rm -rf "$results/app-unit.xcresult" "$results/app-ui.xcresult"

xcodebuild build-for-testing -project "$project" -scheme SampleApp -destination "$destination" \
  -derivedDataPath "$derived" -quiet

status=0
xcodebuild test-without-building -project "$project" -scheme SampleApp -destination "$destination" \
  -derivedDataPath "$derived" -only-testing:SampleAppTests \
  -resultBundlePath "$results/app-unit.xcresult" -quiet || status=1

TEST_RUNNER_OATHID_ISSUER=${OATHID_ISSUER:-http://localhost:8000} \
  TEST_RUNNER_MAILPIT_URL=${MAILPIT_URL:-http://127.0.0.1:8025} \
  xcodebuild test-without-building -project "$project" -scheme SampleApp -destination "$destination" \
  -derivedDataPath "$derived" -only-testing:"${E2E_ONLY:-SampleAppUITests}" \
  -retry-tests-on-failure -test-iterations "${E2E_ITERATIONS:-3}" \
  -resultBundlePath "$results/app-ui.xcresult" -quiet || status=1

# A test that passed only in a repeat: write it to the job summary, thus a person sees
# an intermittent failure.
repeated=$(xcrun xcresulttool get test-results tests --path "$results/app-ui.xcresult" 2>/dev/null |
  jq -r '[.. | objects | select(.nodeType == "Test Case" and .result == "Passed")
    | select([.children[]? | select(.nodeType == "Repetition" and .result == "Failed")] | length > 0)
    | .name] | .[]' || true)
if [ -n "$repeated" ]; then
  echo "test-app: these UI tests failed one time and passed in a repeat: $repeated" >&2
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '### UI tests that passed in a repeat\n\n%s\n' "$repeated" >>"$GITHUB_STEP_SUMMARY"
  fi
fi

for bundle in app-unit app-ui; do
  xcrun xcresulttool get test-results summary --path "$results/$bundle.xcresult" |
    jq -r --arg b "$bundle" '"\($b): \(.result), \(.passedTests) passed, \(.failedTests) failed, \(.skippedTests) skipped"'
  skipped=$(xcrun xcresulttool get test-results summary --path "$results/$bundle.xcresult" | jq '.skippedTests')
  if [ "$skipped" -ne 0 ]; then
    echo "test-app: $bundle has $skipped skipped tests. The end-to-end gate permits no skip." >&2
    status=1
  fi
done
exit "$status"
