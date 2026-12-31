#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ -n "${RELEASE_VERSION:-}" ]]; then
  version="$RELEASE_VERSION"
elif version_tag="$(git describe --tags --exact-match 2>/dev/null)"; then
  version="${version_tag#v}"
else
  commit_count="$(git rev-list --count HEAD)"
  commit_hash="$(git rev-parse --short HEAD)"
  version="0.0.0-dev.${commit_count}+${commit_hash}"
fi

if [[ $# -eq 0 ]]; then
  printf '%s\n' "$version"
  exit 0
fi

# Preserve the full version in the archive name. Bundle version keys take
# numeric components, including for prerelease and development builds.
bundle_version="${version%%[-+]*}"
for plist in "$@"; do
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $bundle_version" "$plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $bundle_version" "$plist"
done

printf '%s\n' "$version"
