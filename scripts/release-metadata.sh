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

source_revision="${SOURCE_REVISION:-$(git rev-parse HEAD)}"
toolchain_description="${TOOLCHAIN_DESCRIPTION:-$(swift --version 2>&1 | head -1)}"
release_repository="${GITHUB_REPOSITORY:-${RELEASE_REPOSITORY:-}}"
if [[ -n "$release_repository" ]] && {
  [[ ! "$release_repository" =~ ^[A-Za-z0-9-]+/[A-Za-z0-9_.-]+$ ]] ||
  [[ "${release_repository#*/}" == . || "${release_repository#*/}" == .. ]];
}; then
  printf '%s\n' 'Invalid release repository metadata.' >&2
  exit 2
fi

# Preserve the full version in the archive name. Bundle version keys take
# numeric components, including for prerelease and development builds.
bundle_version="${version%%[-+]*}"

set_plist_value() {
  local key=$1
  local value=$2
  local plist=$3
  if /usr/libexec/PlistBuddy -c "Print :$key" "$plist" >/dev/null 2>&1; then
    /usr/libexec/PlistBuddy -c "Set :$key $value" "$plist"
  else
    /usr/libexec/PlistBuddy -c "Add :$key string $value" "$plist"
  fi
}

for plist in "$@"; do
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $bundle_version" "$plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $bundle_version" "$plist"
  set_plist_value "EnMaaSBuildVersion" "$version" "$plist"
  set_plist_value "EnMaaSSourceRevision" "$source_revision" "$plist"
  set_plist_value "EnMaaSToolchain" "$toolchain_description" "$plist"
  if [[ -n "$release_repository" ]]; then
    set_plist_value "EnMaaSReleaseRepository" "$release_repository" "$plist"
  elif /usr/libexec/PlistBuddy -c "Print :EnMaaSReleaseRepository" "$plist" >/dev/null 2>&1; then
    /usr/libexec/PlistBuddy -c "Delete :EnMaaSReleaseRepository" "$plist"
  fi
done

printf '%s\n' "$version"
