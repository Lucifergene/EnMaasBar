#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
release="$ROOT/scripts/release-artifacts.sh"
tag="${1:-v0.0.0-rc.1}"

"$release" validate-tag "$tag"
[[ "$(uname -s)" == Darwin ]] || { printf 'Run on macOS with Podman available.\n' >&2; exit 1; }
podman info >/dev/null

mkdir -p "$ROOT/dist"
output="$(mktemp -d "$ROOT/dist/release-dry-run.XXXXXX")"
assets="$output/assets"
assessment="$output/macos-assessment.txt"
notes="$output/release-notes.md"
printf 'Dry run output: %s\n' "$output"

"$release" macos-app "$tag" "$assets" "$assessment"
"$release" macos-cli "$tag" "$assets"
for arch in amd64 arm64; do
  "$release" linux-deb "$tag" "$assets" "$arch"
  "$release" linux-cli "$tag" "$assets" "$arch" "$assets"
done
"$release" assemble "$tag" "$assets" "$assessment" "$notes"
"$release" verify "$tag" "$assets"

printf '\nAssets that would be uploaded for %s:\n' "$tag"
(
  cd "$assets"
  cat SHA256SUMS
  shasum -a 256 SHA256SUMS
)
printf '\nRelease notes draft: %s\n' "$notes"
