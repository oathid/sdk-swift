#!/bin/sh
# Tests of scripts/ci/matrix-result.sh. The script exits with 1 if a
# case fails.
set -eu

script=$(cd "$(dirname "$0")" && pwd)/matrix-result.sh
failures=0
cases=0

# expect RESULT CODE EXPECTED_STATUS DESCRIPTION
expect() {
  cases=$((cases + 1))
  got=0
  "$script" "$1" "$2" >/dev/null 2>&1 || got=$?
  if [ "$got" != "$3" ]; then
    echo "FAIL: $4: expected exit status $3, got $got"
    failures=$((failures + 1))
  fi
}

expect success true 0 "all jobs of the matrix passed on a code change"
expect success "" 1 "all jobs of the matrix passed after a failed classifier"
expect success TRUE 1 "a code value in capital letters"
expect skipped false 0 "the matrix skipped on a docs-only change"
expect skipped true 1 "the matrix skipped on a code change"
expect skipped "" 1 "the matrix skipped after a failed classifier"
expect failure true 1 "a job of the matrix failed"
expect failure false 1 "a job of the matrix failed on a docs-only change"
expect cancelled true 1 "a job of the matrix was cancelled"
expect "" true 1 "no result"
expect SUCCESS true 1 "a result in capital letters"

if [ "$failures" -gt 0 ]; then
  echo "$failures of $cases cases failed."
  exit 1
fi
echo "All $cases cases passed."
