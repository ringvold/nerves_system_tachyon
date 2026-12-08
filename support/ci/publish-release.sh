#!/usr/bin/env bash
# Attach files to the release for a tag on pushin.eu. The release is created
# if it does not exist, as a prerelease with the message of the tag as notes:
# an artifact from CI has not been run on a board, so promoting it to a full
# release is left to a person.
#
#   support/ci/publish-release.sh <tag> <file>...
#
# PUSHIN_TOKEN must hold a personal access token with read/write access to
# releases.
set -euo pipefail

API="https://api.pushin.eu/api/v1"
REPO="ringvold/nerves_system_tachyon"

if [ "$#" -lt 2 ]; then
  echo "usage: $0 <tag> <file>..." >&2
  exit 1
fi

if [ -z "${PUSHIN_TOKEN:-}" ]; then
  echo "PUSHIN_TOKEN is not set." >&2
  exit 1
fi

tag="$1"
shift

api() { curl -sS --fail-with-body -H "Authorization: Bearer $PUSHIN_TOKEN" "$@"; }
json_field() { python3 -c 'import sys, json; print(json.load(sys.stdin).get(sys.argv[1], ""))' "$1"; }

release_id=$(curl -sS -H "Authorization: Bearer $PUSHIN_TOKEN" \
  "$API/repos/$REPO/releases/tags/$tag" | json_field id || true)

if [ -z "$release_id" ]; then
  notes=$(git tag -l --format='%(contents)' "$tag")
  release_id=$(python3 -c 'import json, sys; print(json.dumps({"tag_name": sys.argv[1], "name": sys.argv[1], "body": sys.argv[2], "prerelease": True}))' "$tag" "$notes" |
    api -X POST -H "Content-Type: application/json" --data-binary @- "$API/repos/$REPO/releases" |
    json_field id)
  echo "Created release $tag"
fi

existing=$(api "$API/repos/$REPO/releases/$release_id/assets?per_page=100" |
  python3 -c 'import sys, json; print("\n".join(a["name"] for a in json.load(sys.stdin)))')

for file in "$@"; do
  asset=$(basename "$file")
  if grep -qxF "$asset" <<<"$existing"; then
    echo "  exists   $asset"
  else
    api -X POST -H "Content-Type: application/octet-stream" --data-binary @"$file" \
      "$API/repos/$REPO/releases/$release_id/assets?name=$asset" >/dev/null
    echo "  uploaded $asset"
  fi
done

echo "https://pushin.eu/$REPO/releases/tag/$tag"
