#!/bin/sh
# CI: the result of a matrix job as one check with a stable name, for the
# ruleset. A matrix job that skips reports one check with the name of the job
# before the expansion, for example "Build and unit tests (Xcode
# ${{ matrix.xcode }})", not one check for each Xcode version. Thus the
# necessary checks of the ruleset are the summary jobs, not the matrix jobs.
#
#   scripts/ci/matrix-result.sh RESULT CODE
#
# RESULT is needs.<matrix job>.result: success, failure, cancelled or skipped.
# CODE is the output "code" of the job "changes": "false" for a docs-only
# change, "true" for a code change, empty if the job "changes" failed.
#
# Exit status 0 if RESULT is "success", or if RESULT is "skipped" and CODE is
# "false". Exit status 1 in all other cases: a failure, a cancel, or a skip of
# a change that is not docs only.
set -eu

result=${1:-}
code=${2:-}

case "$result" in
  success)
    echo "matrix-result.sh: each job of the matrix passed."
    exit 0
    ;;
  skipped)
    if [ "$code" = "false" ]; then
      echo "matrix-result.sh: the change is docs only, thus the matrix skipped."
      exit 0
    fi
    echo "matrix-result.sh: the matrix skipped, but the change is not docs only (code=\"$code\")." >&2
    exit 1
    ;;
  *)
    echo "matrix-result.sh: the result of the matrix is \"$result\"." >&2
    exit 1
    ;;
esac
