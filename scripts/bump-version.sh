#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

version=${1:-}
version=${version#[vV]}
if [[ ! "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]]; then
  echo "Usage: $0 2.82.2" >&2
  exit 2
fi
project=jitouch/Jitouch/Jitouch.xcodeproj/project.pbxproj
if ! git diff --cached --quiet || ! git diff --quiet -- "$project"; then
  echo "Commit staged changes and project edits before bumping the version." >&2
  exit 1
fi
if git show-ref --verify --quiet "refs/tags/v$version"; then
  echo "Tag v$version already exists." >&2
  exit 1
fi
# Only edit bundle versions. SWIFT_VERSION controls the language mode.
sed -E -i '' "s/^([[:space:]]*(CURRENT_PROJECT_VERSION|MARKETING_VERSION) = ).*;$/\\1\"$version\";/" "$project"
git add -- "$project"
git commit -m "Bump version to $version"
git tag -s "v$version" -m "Jitouch v$version"
