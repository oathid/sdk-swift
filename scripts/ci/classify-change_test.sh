#!/bin/sh
# Tests of scripts/ci/classify-change.sh. Each case runs in a new
# temporary git repository. The script exits with 1 if a case fails.
set -eu

script=$(cd "$(dirname "$0")" && pwd)/classify-change.sh
failures=0
cases=0
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT

setup() {
  repo=$(mktemp -d "$root/repo.XXXXXX")
  cd "$repo"
  # A test repository must not use the git directory of the hook that runs it.
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
  git init -q -b main
  git config user.name test
  git config user.email test@example.com
  # The default of git diff. A global configuration with diff.renames=false
  # must not hide a classifier that sees only the new path of a rename.
  git config diff.renames true
  mkdir -p docs/how-to Sources/OathID
  echo "# Readme" >README.md
  echo "import Foundation" >Sources/OathID/Flow.swift
  git add -A
  git commit -q -m "chore: start"
  base=$(git rev-parse HEAD)
}

change() {
  for file in "$@"; do
    mkdir -p "$(dirname "$file")"
    echo "change" >>"$file"
  done
  git add -A
  git commit -q -m "change"
}

move() {
  mkdir -p "$(dirname "$2")"
  git mv "$1" "$2"
  git commit -q -m "move"
}

expect() {
  cases=$((cases + 1))
  got=$("$script" "$1" "$2" "$3")
  if [ "$got" != "$4" ]; then
    echo "FAIL: $5: expected $4, got $got"
    failures=$((failures + 1))
  fi
}

setup
change CONTRIBUTING.md SECURITY.md docs/how-to/verify.md changelog.d/added-x.md Examples/SampleApp/README.md
expect pull_request "$base" HEAD "code=false" "Markdown files and docs/ only"

setup
change .github/ISSUE_TEMPLATE/bug.yml .github/ISSUE_TEMPLATE/config.yml
expect pull_request "$base" HEAD "code=false" "issue templates only"

setup
change README.md
expect pull_request "$base" HEAD "code=true" "README.md at the root, which has the quickstart"

setup
change CONTRIBUTING.md Sources/OathID/Flow.swift
expect pull_request "$base" HEAD "code=true" "a Markdown file and a source file"

setup
move Sources/OathID/Flow.swift docs/Flow.swift
expect pull_request "$base" HEAD "code=true" "a move of a source file into docs/"

setup
move README.md docs/quickstart.md
expect pull_request "$base" HEAD "code=true" "a move of README.md at the root into docs/"

setup
change docs/how-to/verify.md
start=$(git rev-parse HEAD)
move docs/how-to/verify.md docs/how-to/signatures.md
expect pull_request "$start" HEAD "code=false" "a move of a Markdown file in docs/"

setup
change .github/workflows/ci.yml
expect push "$base" HEAD "code=true" "a workflow file"

setup
change docs/diagram.svg
expect push "$base" HEAD "code=false" "a file in docs/ that is not Markdown"

setup
change "Sources/OathID/notes.md.swift"
expect push "$base" HEAD "code=true" "a file that only contains .md in its name"

setup
change CONTRIBUTING.md
expect workflow_dispatch "$base" HEAD "code=true" "a manual run"

setup
change CONTRIBUTING.md
expect push "" HEAD "code=true" "an empty base"
expect push 0000000000000000000000000000000000000000 HEAD "code=true" "an all-zero base"
expect push 1234567890abcdef1234567890abcdef12345678 HEAD "code=true" "a base that git does not know"

setup
expect push "$base" HEAD "code=true" "no changed files"

setup
git switch -q -c feature
change docs/guide.md
feature=$(git rev-parse HEAD)
git switch -q main
change Sources/OathID/Flow.swift
main=$(git rev-parse HEAD)
expect pull_request "$main" "$feature" "code=false" "a pull request that does not contain a later code commit of main"

# A push to main compares with the last release tag. A run with no release (for
# example, main moved before the release) must not hide a code commit from the
# next push of docs.
setup
git tag v0.1.0
change Sources/OathID/Flow.swift
unreleased=$(git rev-parse HEAD)
change docs/guide.md
expect push "$unreleased" HEAD "code=true" "a push of docs after a code commit with no release"

setup
git tag v0.1.0
change CONTRIBUTING.md
docs=$(git rev-parse HEAD)
change docs/guide.md
expect push "$docs" HEAD "code=false" "a push of docs with only docs since the last release"

setup
git tag v0.1.0
change Sources/OathID/Flow.swift
code=$(git rev-parse HEAD)
change CHANGELOG.md
git tag v0.2.0
expect push "$code" HEAD "code=false" "the changelog commit of a release, which has the tag"

setup
git tag v0.1.0
change Sources/OathID/Flow.swift
main=$(git rev-parse HEAD)
git switch -q -c feature
change docs/guide.md
expect pull_request "$main" HEAD "code=false" "a pull request keeps the merge-base rule, not the tag"

if [ "$failures" -gt 0 ]; then
  echo "$failures of $cases cases failed."
  exit 1
fi
echo "All $cases cases passed."
