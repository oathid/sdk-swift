#!/bin/sh
# CI: classify the files of a push or a pull request as "docs only" or "code".
#
#   scripts/ci/classify-change.sh <event> <base> <head>
#
# The script writes "code=true" or "code=false" to standard output, in the
# format of $GITHUB_OUTPUT. A change is docs only when each changed file is one
# of these files:
#
# - a Markdown file (*.md), but not README.md at the root: the job quickstart
#   builds the quickstart of README.md
# - a file in docs/ or in .github/ISSUE_TEMPLATE/.
#
# Then CI skips the macOS jobs build, quickstart and e2e. In all other cases
# the result is "code=true":
#
# - the event is workflow_dispatch, or the base is empty or all zeros
# - git does not know the base or the head (for example after a force push)
# - the change has no files.
#
# The script compares the merge base of <base> and <head> with <head>. Thus a
# pull request does not see the commits of main that it does not contain.
#
# For a push, the script compares with the last release tag (v*.*.*) of <head>
# in place of <base>, if that tag is an ancestor of <base>. A run can end with
# no release, for example when main moved before the release. Then the next
# push gets "code=true" if a commit since the tag changed code, also if the push
# has only docs. Thus CI and the release run for the unreleased commit. The
# changelog commit of a release has the tag itself: the push rule applies.
set -eu
event=${1:?usage: classify-change.sh <event> <base> <head>}
base=${2:-}
head=${3:?usage: classify-change.sh <event> <base> <head>}

code() {
  echo "code=$1"
  exit 0
}

[ "$event" = workflow_dispatch ] && code true
case "$base" in
  "" | 0000000000000000000000000000000000000000) code true ;;
esac
git cat-file -e "$base^{commit}" 2>/dev/null || code true
git cat-file -e "$head^{commit}" 2>/dev/null || code true

if [ "$event" = push ]; then
  tag=$(git describe --tags --abbrev=0 --match 'v[0-9]*.[0-9]*.[0-9]*' "$head" 2>/dev/null || true)
  if [ -n "$tag" ] && git merge-base --is-ancestor "$tag" "$base"; then
    base=$tag
  fi
fi

# --no-renames: git diff finds renames by default, and --name-only then gives
# only the new path. A move of a source file into docs/ must give the two
# paths, thus the removed path makes the change "code".
files=$(git diff --name-only --no-renames "$base...$head")
[ -n "$files" ] || code true

# README.md at the root is code: the job quickstart builds its quickstart.
printf '%s\n' "$files" | grep -qxF README.md && code true
# A file that is not Markdown, not in docs/ and not in .github/ISSUE_TEMPLATE/
# makes the change "code".
other=$(printf '%s\n' "$files" | grep -v -E '(\.md$|^docs/|^\.github/ISSUE_TEMPLATE/)' || true)
[ -n "$other" ] && code true
code false
