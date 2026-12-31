#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PACKAGING="$ROOT/Integrations/Linux/packaging"

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

verify_universal() {
  local arches
  arches="$(lipo -archs "$1")"
  [[ "$arches" == "arm64 x86_64" || "$arches" == "x86_64 arm64" ]] ||
    fail "Expected arm64 and x86_64 in $1, found: $arches"
}

action="${1:-}"
tag="${2:-}"
number='(0|[1-9][0-9]*)'
tag_pattern="^v$number\.$number\.$number(-rc[0-9A-Za-z-]*(\.[0-9A-Za-z-]+)*)?$"
[[ "$tag" =~ $tag_pattern ]] || fail "Expected a release tag vX.Y.Z or vX.Y.Z-rc*, got: $tag"

version="${tag#v}"
deb_prerelease_separator='~'
deb_version="${version/-/$deb_prerelease_separator}"
zip="EnMaaSMenuBar-$tag-macos-universal.zip"

release_names() {
  printf '%s\n' "$zip" \
    "enmaas-companion-$tag-linux-amd64.deb" \
    "enmaas-companion-$tag-linux-arm64.deb" \
    "enmaas-$tag-macos-arm64.tar.gz" \
    "enmaas-$tag-macos-x86_64.tar.gz" \
    "enmaas-$tag-linux-x86_64.tar.gz" \
    "enmaas-$tag-linux-arm64.tar.gz"
}

checksums() (
  cd "$1" || exit 1
  expected="$(release_names | LC_ALL=C sort)"
  actual="$(find . -mindepth 1 -maxdepth 1 ! -name SHA256SUMS | sed 's|^\./||' | LC_ALL=C sort)" ||
    exit 1
  if [[ "$actual" != "$expected" ]]; then
    diff -u <(printf '%s\n' "$expected") <(printf '%s\n' "$actual") >&2
    exit 1
  fi

  while IFS= read -r asset; do
    [[ -f "$asset" && -s "$asset" && ! -L "$asset" ]] || fail "Invalid asset: $asset"
    shasum -a 256 "$asset" || fail "Could not hash asset: $asset"
  done <<< "$expected"
)

case "$action" in
  validate-tag)
    ;;
  macos-app)
    output="${3:?Pass the output directory}"
    assessment="${4:?Pass the assessment output file}"
    mkdir -p "$output"
    CODESIGN_IDENTITY='' RELEASE_VERSION="$version" "$ROOT/scripts/build-app.sh"
    (
      cd "$ROOT/dist"
      verify_universal EnMaaSMenuBar.app/Contents/MacOS/EnMaaSMenuBar
      verify_universal EnMaaSMenuBar.app/Contents/PlugIns/EnMaaSWidget.appex/Contents/MacOS/EnMaaSWidget
      shasum -a 256 -c SHA256SUMS
    )
    cp "$ROOT/dist/$zip" "$output/"
    (
      cd "$ROOT/dist"
      status=0
      spctl -a -vv EnMaaSMenuBar.app || status=$?
      printf 'spctl exit status: %s\n' "$status"
      # Exit 3 is a policy rejection, expected with ad-hoc signing.
      [[ "$status" == 0 || "$status" == 3 ]]
    ) > "$assessment" 2>&1
    build_version="$(/usr/libexec/PlistBuddy -c 'Print :EnMaaSBuildVersion' \
      "$ROOT/dist/EnMaaSMenuBar.app/Contents/Info.plist")"
    source_revision="$(/usr/libexec/PlistBuddy -c 'Print :EnMaaSSourceRevision' \
      "$ROOT/dist/EnMaaSMenuBar.app/Contents/Info.plist")"
    toolchain="$(/usr/libexec/PlistBuddy -c 'Print :EnMaaSToolchain' \
      "$ROOT/dist/EnMaaSMenuBar.app/Contents/Info.plist")"
    printf 'Build version: %s\n' "$build_version" >> "$assessment"
    printf 'Source revision: %s\n' "$source_revision" >> "$assessment"
    printf 'Toolchain: %s\n' "$toolchain" >> "$assessment"
    cat "$assessment"
    ;;
  linux-deb)
    output="${3:?Pass the output directory}"
    arch="${4:?Pass amd64 or arm64}"
    [[ "$arch" == amd64 || "$arch" == arm64 ]] || fail "Unsupported Debian architecture: $arch"
    DEB_ARCHES="$arch" DEB_VERSION="$deb_version-1" "$PACKAGING/build-debs.sh"
    DEB_ARCHES="$arch" DEB_VERSION="$deb_version-2" "$PACKAGING/build-debs.sh"
    DEB_ARCH="$arch" DEB_VERSION="$deb_version-1" DEB_UPGRADE_VERSION="$deb_version-2" \
      "$PACKAGING/verify-debs.sh"
    mkdir -p "$output"
    cp "$ROOT/dist/linux/enmaas-companion_${deb_version}-1_${arch}.deb" \
      "$output/enmaas-companion-$tag-linux-$arch.deb"
    ;;
  macos-cli)
    output="${3:?Pass the output directory}"
    mkdir -p "$output"
    (cd "$ROOT" && swift build -c release --arch arm64 --arch x86_64 --product enmaas)
    if [ -d "$ROOT/.build/out/Products/Release" ]; then universal="$ROOT/.build/out/Products/Release/enmaas"; else universal="$ROOT/.build/apple/Products/Release/enmaas"; fi
    verify_universal "$universal"
    stage="$(mktemp -d)"
    trap 'rm -rf "$stage"' EXIT
    for arch in arm64 x86_64; do
      lipo "$universal" -thin "$arch" -output "$stage/enmaas"
      # Re-sign each standalone executable after thinning the universal file.
      codesign --force --sign - "$stage/enmaas"
      codesign --verify --strict "$stage/enmaas"
      [[ "$(lipo -archs "$stage/enmaas")" == "$arch" ]] || fail "Incorrect CLI slice: $arch"
      COPYFILE_DISABLE=1 tar -czf "$output/enmaas-$tag-macos-$arch.tar.gz" -C "$stage" enmaas
    done
    ;;
  linux-cli)
    output="${3:?Pass the output directory}"
    arch="${4:?Pass amd64 or arm64}"
    package_dir="${5:?Pass the directory with the verified Debian package}"
    case "$arch" in
      amd64) cpu=x86_64 ;;
      arm64) cpu=arm64 ;;
      *) fail "Unsupported Debian architecture: $arch" ;;
    esac
    package="enmaas-companion-$tag-linux-$arch.deb"
    stage="$(mktemp -d)"
    trap 'rm -rf "$stage"' EXIT
    # The .deb already builds and exercises the release CLI on this CPU.
    if [[ "$(uname -s)" == Linux ]]; then
      dpkg-deb --fsys-tarfile "$package_dir/$package"
    else
      podman run --rm --platform "linux/$arch" -v "$package_dir:/packages:ro" \
        ubuntu:24.04 dpkg-deb --fsys-tarfile "/packages/$package"
    fi | tar -xOf - ./usr/libexec/enmaas > "$stage/enmaas"
    [[ -s "$stage/enmaas" ]] || fail "Missing CLI in $package"
    chmod 755 "$stage/enmaas"
    mkdir -p "$output"
    COPYFILE_DISABLE=1 tar -czf "$output/enmaas-$tag-linux-$cpu.tar.gz" -C "$stage" enmaas
    ;;
  assemble)
    assets="${3:?Pass the assets directory}"
    assessment="${4:?Pass the macOS assessment file}"
    notes="${5:?Pass the notes output file}"
    [[ -s "$assessment" ]] || fail "Missing macOS assessment"
    sums="$(checksums "$assets")"
    printf '%s\n' "$sums" > "$assets/SHA256SUMS"
    cat > "$notes" <<EOF
# EnMaasBar $tag

EnMaasBar displays EnMaaS cost estimates. Use your invoices for billed amounts, and review
the reporting period, data-through date, and cost basis when comparing usage.

## macOS

The universal app and embedded widget passed \`codesign --verify --deep --strict\`.
Gatekeeper assessment and build provenance:

\`\`\`text
$(cat "$assessment")
\`\`\`

This build is signed ad-hoc. After checking the archive against \`SHA256SUMS\`,
extract and move the app to Applications. Try right-clicking it and choosing
**Open**. If Gatekeeper still blocks it, clear quarantine on this app with
\`xattr -d com.apple.quarantine /Applications/EnMaaSMenuBar.app\` and open it again.

After a Homebrew cask upgrade, open the new app once to register its embedded
widget extension. If a placed widget disappears or shows the old version,
remove it and add it again.
EOF
    ;;
  verify)
    assets="${3:?Pass the assets directory}"
    sums="$(checksums "$assets")"
    [[ -f "$assets/SHA256SUMS" && ! -L "$assets/SHA256SUMS" ]] || fail "Missing SHA256SUMS"
    printf '%s\n' "$sums" | diff -u "$assets/SHA256SUMS" -
    ;;
  *)
    fail "Unknown release artifact action: $action"
    ;;
esac
