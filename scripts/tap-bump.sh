#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TAP_DIR="$ROOT/packaging/homebrew-tap"
TAG=""
REPO=""
MANIFEST_DIR=""
OPEN_DIFF=false
RUN_AUDIT=true

usage() {
  cat <<'USAGE'
Usage: scripts/tap-bump.sh --tag vX.Y.Z --repo OWNER/REPO [options]

Options:
  --manifest-dir DIR  Use a local release-asset directory instead of GitHub.
  --tap-dir DIR       Update a copy of the tap for local verification.
  --open-diff         Open the generated diff after printing it.
  --skip-audit        Skip Homebrew audit; intended for offline tests only.
USAGE
}

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag)
      [[ $# -ge 2 ]] || fail "Missing value for --tag"
      TAG=$2
      shift 2
      ;;
    --repo)
      [[ $# -ge 2 ]] || fail "Missing value for --repo"
      REPO=$2
      shift 2
      ;;
    --manifest-dir)
      [[ $# -ge 2 ]] || fail "Missing value for --manifest-dir"
      MANIFEST_DIR=$2
      shift 2
      ;;
    --tap-dir)
      [[ $# -ge 2 ]] || fail "Missing value for --tap-dir"
      TAP_DIR=$2
      shift 2
      ;;
    --open-diff)
      OPEN_DIFF=true
      shift
      ;;
    --skip-audit)
      RUN_AUDIT=false
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      fail "Unknown option: $1"
      ;;
  esac
done

number='(0|[1-9][0-9]*)'
[[ "$TAG" =~ ^v$number\.$number\.$number$ ]] ||
  fail "Expected a stable release tag vX.Y.Z, got: $TAG"
[[ -n "$REPO" ]] || fail "Pass --repo OWNER/REPO"
[[ "$REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] ||
  fail "Expected --repo in OWNER/REPO form, got: $REPO"

VERSION=${TAG#v}
CASK_FILE=$TAP_DIR/Casks/enmaas-menubar.rb
FORMULA_FILE=$TAP_DIR/Formula/enmaas.rb
[[ -f "$CASK_FILE" ]] || fail "Missing cask: $CASK_FILE"
[[ -f "$FORMULA_FILE" ]] || fail "Missing formula: $FORMULA_FILE"

if [[ -z "$MANIFEST_DIR" ]]; then
  command -v gh >/dev/null 2>&1 ||
    fail "gh is required unless --manifest-dir is supplied"
  release_json=$(gh release view "$TAG" --repo "$REPO" --json isDraft,isPrerelease,tagName,url)
  jq -e --arg tag "$TAG" '.isDraft == false and .isPrerelease == false and .tagName == $tag' \
    <<< "$release_json" >/dev/null ||
    fail "Refusing to bump a draft or prerelease: $TAG"
  MANIFEST_DIR=$(mktemp -d)
  gh release download "$TAG" --repo "$REPO" --dir "$MANIFEST_DIR"
else
  [[ -d "$MANIFEST_DIR" ]] || fail "Missing manifest directory: $MANIFEST_DIR"
fi

[[ -f "$MANIFEST_DIR/SHA256SUMS" ]] || fail "Missing SHA256SUMS in $MANIFEST_DIR"
"$ROOT/scripts/release-artifacts.sh" verify "$TAG" "$MANIFEST_DIR"

ZIP_ASSET="EnMaaSMenuBar-$TAG-macos-universal.zip"
MACOS_ARM64_ASSET="enmaas-$TAG-macos-arm64.tar.gz"
MACOS_X86_64_ASSET="enmaas-$TAG-macos-x86_64.tar.gz"
LINUX_X86_64_ASSET="enmaas-$TAG-linux-x86_64.tar.gz"
LINUX_ARM64_ASSET="enmaas-$TAG-linux-arm64.tar.gz"

checksum_for() {
  local asset=$1
  awk -v name="$asset" '$2 == name { print $1; found = 1 } END { if (!found) exit 1 }' \
    "$MANIFEST_DIR/SHA256SUMS"
}

ZIP_SHA=$(checksum_for "$ZIP_ASSET") || fail "Missing checksum for $ZIP_ASSET"
MACOS_ARM64_SHA=$(checksum_for "$MACOS_ARM64_ASSET") || fail "Missing checksum for $MACOS_ARM64_ASSET"
MACOS_X86_64_SHA=$(checksum_for "$MACOS_X86_64_ASSET") || fail "Missing checksum for $MACOS_X86_64_ASSET"
LINUX_X86_64_SHA=$(checksum_for "$LINUX_X86_64_ASSET") || fail "Missing checksum for $LINUX_X86_64_ASSET"
LINUX_ARM64_SHA=$(checksum_for "$LINUX_ARM64_ASSET") || fail "Missing checksum for $LINUX_ARM64_ASSET"

ORIGINAL_CASK=$(cat "$CASK_FILE")
ORIGINAL_FORMULA=$(cat "$FORMULA_FILE")

ruby - "$CASK_FILE" "$FORMULA_FILE" "$VERSION" "$REPO" \
  "$ZIP_SHA" "$MACOS_ARM64_SHA" "$MACOS_X86_64_SHA" \
  "$LINUX_X86_64_SHA" "$LINUX_ARM64_SHA" <<'RUBY'
paths = ARGV.shift(2)
version, repo, zip_sha, mac_arm64_sha, mac_x86_64_sha, linux_x86_64_sha, linux_arm64_sha = ARGV
digests = {
  'EnMaaSMenuBar-v#{version}-macos-universal.zip' => zip_sha,
  'enmaas-v#{version}-macos-arm64.tar.gz' => mac_arm64_sha,
  'enmaas-v#{version}-macos-x86_64.tar.gz' => mac_x86_64_sha,
  'enmaas-v#{version}-linux-x86_64.tar.gz' => linux_x86_64_sha,
  'enmaas-v#{version}-linux-arm64.tar.gz' => linux_arm64_sha
}

paths.each do |path|
  lines = File.readlines(path)
  current_asset =
    if File.basename(path) == 'enmaas-menubar.rb'
      'EnMaaSMenuBar-v#{version}-macos-universal.zip'
    else
      nil
    end
  updated = lines.map do |line|
    case line
    when /^[[:space:]]*GITHUB_REPO = ".*"/
      line.sub(/GITHUB_REPO = ".*"/, %(GITHUB_REPO = "#{repo}"))
    when /^\s*version ".*"$/
      line.sub(/version ".*"/, %(version "#{version}"))
    when /^\s*url ".*"$/
      current_asset = line[/EnMaaSMenuBar-v\#\{version\}-macos-universal\.zip|enmaas-v\#\{version\}-(?:macos|linux)-(?:arm64|x86_64)\.tar\.gz/]
      line
    when /^\s*sha256 ".*"$/
      digest = digests.fetch(current_asset) do
        raise "Cannot match sha256 line to a release asset in #{path}"
      end
      line.sub(/sha256 ".*"/, %(sha256 "#{digest}"))
    else
      line
    end
  end
  File.write(path, updated.join)
end
RUBY

printf '%s\n' "Tap bump for $TAG"
diff -u --label "a/Casks/enmaas-menubar.rb" \
  --label "b/Casks/enmaas-menubar.rb" \
  <(printf '%s\n' "$ORIGINAL_CASK") "$CASK_FILE" || true
diff -u --label "a/Formula/enmaas.rb" \
  --label "b/Formula/enmaas.rb" \
  <(printf '%s\n' "$ORIGINAL_FORMULA") "$FORMULA_FILE" || true

if [[ "$RUN_AUDIT" == true ]]; then
  brew audit --strict --online "$CASK_FILE" "$FORMULA_FILE"
fi

if [[ "$OPEN_DIFF" == true ]]; then
  patch_file=$(mktemp -d)/tap-bump.patch
  {
    diff -u --label "a/Casks/enmaas-menubar.rb" \
      --label "b/Casks/enmaas-menubar.rb" \
      <(printf '%s\n' "$ORIGINAL_CASK") "$CASK_FILE" || true
    diff -u --label "a/Formula/enmaas.rb" \
      --label "b/Formula/enmaas.rb" \
      <(printf '%s\n' "$ORIGINAL_FORMULA") "$FORMULA_FILE" || true
  } > "$patch_file"
  open "$patch_file"
fi
