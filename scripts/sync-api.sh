#!/bin/sh
# Copies the contract of oathid/oathid into openapi/ (SDK plan, section 5.1):
# the OpenAPI documents of api/openapi/ and, if they exist, the contract test
# vectors of api/vectors/. openapi/SOURCE gives the server release and commit.
#
#   scripts/sync-api.sh [<ref>]
#
# <ref> is a tag or a commit of oathid/oathid. The default is the latest
# release tag (v*.*.*). The variable OATHID_REPOSITORY gives a different
# source repository, for example a local checkout (default:
# https://github.com/oathid/oathid.git). Commit openapi/ in one commit with
# the code changes that the new contract needs.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
source_repo=${OATHID_REPOSITORY:-https://github.com/oathid/oathid.git}
ref=${1:-}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git init -q "$work/oathid"
if [ -z "$ref" ]; then
  ref=$(git -c versionsort.suffix=- ls-remote --tags --refs --sort=-v:refname "$source_repo" 'v*.*.*' |
    sed -n '1s|.*refs/tags/||p')
  if [ -z "$ref" ]; then
    echo "sync-api: $source_repo has no release tag." >&2
    exit 1
  fi
fi
git -C "$work/oathid" fetch -q --depth 1 "$source_repo" "$ref"
git -C "$work/oathid" checkout -q FETCH_HEAD
commit=$(git -C "$work/oathid" rev-parse HEAD)

if [ ! -f "$work/oathid/api/openapi/flow.yaml" ]; then
  echo "sync-api: $ref has no api/openapi/flow.yaml." >&2
  exit 1
fi

rm -rf "$root/openapi"
mkdir -p "$root/openapi"
files=""
for path in "$work/oathid/api/openapi/"*.yaml; do
  cp "$path" "$root/openapi/"
  files="$files ${path##*/}"
done
paths="api/openapi"
if [ -d "$work/oathid/api/vectors" ]; then
  cp -R "$work/oathid/api/vectors" "$root/openapi/vectors"
  paths="api/openapi api/vectors"
fi
{
  echo "# The source of the copy of the contract in this folder. Do not change it by hand: run scripts/sync-api.sh."
  echo "repository: oathid/oathid"
  echo "ref: $ref"
  echo "commit: $commit"
  echo "paths: $paths"
  echo "files:$files"
} >"$root/openapi/SOURCE"
echo "sync-api: copied $paths of oathid/oathid $ref ($commit) to openapi/."
