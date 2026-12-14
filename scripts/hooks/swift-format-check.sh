#!/bin/sh
# pre-commit and CI: the Swift files obey .swift-format (swift-format of the
# Swift toolchain, Apache-2.0).
#
#   scripts/hooks/swift-format-check.sh [<files>]
#
# Without arguments, the script examines all tracked Swift files. With
# arguments, it examines only the Swift files among them.
set -eu
if [ "$#" -eq 0 ]; then
  # shellcheck disable=SC2046 # One argument for each tracked file.
  set -- $(git ls-files '*.swift')
fi
files=""
for path in "$@"; do
  case "$path" in
    *.swift) [ -f "$path" ] && files="$files $path" ;;
  esac
done
[ -n "$files" ] || exit 0
# shellcheck disable=SC2086 # The tracked Swift files have no spaces.
if ! swift format lint --strict $files; then
  echo "swift-format: run 'swift format -i <file>' on the files above." >&2
  exit 1
fi
