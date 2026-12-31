#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/EnMaaSMenuBar.app"
STAGING="$ROOT/dist/.EnMaaSMenuBar.app.staging"
STAGING_CONTENTS="$STAGING/Contents"
STAGING_MACOS="$STAGING_CONTENTS/MacOS"
STAGING_PLUGINS="$STAGING_CONTENTS/PlugIns"
STAGING_APPEX="$STAGING_PLUGINS/EnMaaSWidget.appex"
STAGING_APPEX_CONTENTS="$STAGING_APPEX/Contents"
STAGING_APPEX_MACOS="$STAGING_APPEX_CONTENTS/MacOS"

SHA256SUMS="$ROOT/dist/SHA256SUMS"
RETIRED_OUTPUT="$ROOT/.build/retired-build-output"
APP_ENTITLEMENTS="Resources/EnMaaSMenuBar.entitlements"
WIDGET_ENTITLEMENTS="Sources/EnMaaSWidget/EnMaaSWidget.entitlements"
SIGNING_IDENTITY="${CODESIGN_IDENTITY:--}"
APP_PROFILE="${APP_PROVISIONING_PROFILE:-}"
WIDGET_PROFILE="${WIDGET_PROVISIONING_PROFILE:-}"
INSTALL_DIR=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install-dir)
      if [[ $# -lt 2 ]]; then
        printf 'usage: %s [--install-dir <directory>]\n' "$0" >&2
        exit 2
      fi
      INSTALL_DIR="$2"
      shift 2
      ;;
    *)
      printf 'usage: %s [--install-dir <directory>]\n' "$0" >&2
      exit 2
      ;;
  esac
done

if [[ -n "$APP_PROFILE" || -n "$WIDGET_PROFILE" ]]; then
  if [[ "$SIGNING_IDENTITY" == - || ! -f "$APP_PROFILE" || ! -f "$WIDGET_PROFILE" ]]; then
    printf 'App Group provisioning requires CODESIGN_IDENTITY and both provisioning profile files.\n' >&2
    exit 2
  fi
fi


# SwiftPM writes --arch build products to .build/out on newer toolchains and
# .build/apple on older ones; accept either.
resolve_build_products() {
  if [ -d "$ROOT/.build/out/Products/Release" ]; then
    printf '%s' "$ROOT/.build/out/Products/Release"
  else
    printf '%s' "$ROOT/.build/apple/Products/Release"
  fi
}

retire_path() {
  local path=$1
  [[ -e "$path" || -L "$path" ]] || return 0
  mkdir -p "$RETIRED_OUTPUT"
  mv "$path" "$RETIRED_OUTPUT/$(basename "$path").$(date +%s).$$"
}

cd "$ROOT"

# SwiftPM emits one universal Mach-O per product when both architectures are
# supplied, so this avoids a separate lipo merge step.
swift build -c release --arch arm64 --arch x86_64 --product EnMaaSMenuBar
swift build -c release --arch arm64 --arch x86_64 --product EnMaaSWidget

BUILD_PRODUCTS="$(resolve_build_products)"

retire_path "$STAGING"
retire_path "$APP"
mkdir -p "$STAGING_MACOS" "$STAGING_APPEX_MACOS" "$ROOT/dist"
cp "$BUILD_PRODUCTS/EnMaaSMenuBar" "$STAGING_MACOS/EnMaaSMenuBar"
cp Resources/Info.plist "$STAGING_CONTENTS/Info.plist"
cp "$BUILD_PRODUCTS/EnMaaSWidget" "$STAGING_APPEX_MACOS/EnMaaSWidget"
cp Sources/EnMaaSWidget/Info.plist "$STAGING_APPEX_CONTENTS/Info.plist"

VERSION="$("$ROOT/scripts/release-metadata.sh" \
  "$STAGING_CONTENTS/Info.plist" \
  "$STAGING_APPEX_CONTENTS/Info.plist")"
ZIP="$ROOT/dist/EnMaaSMenuBar-v${VERSION}-macos-universal.zip"
retire_path "$ZIP"
retire_path "$SHA256SUMS"

# Clear previous profiles because ditto merges existing bundles.
rm -f "$STAGING_CONTENTS/embedded.provisionprofile" \
  "$STAGING_APPEX_CONTENTS/embedded.provisionprofile" \
  "$APP/Contents/embedded.provisionprofile" \
  "$APP/Contents/PlugIns/EnMaaSWidget.appex/Contents/embedded.provisionprofile"
if [[ -n "$APP_PROFILE" ]]; then
  cp "$APP_PROFILE" "$STAGING_CONTENTS/embedded.provisionprofile"
  cp "$WIDGET_PROFILE" "$STAGING_APPEX_CONTENTS/embedded.provisionprofile"
fi

ditto "$STAGING" "$APP"

codesign --force --sign "$SIGNING_IDENTITY" \
  --entitlements "$WIDGET_ENTITLEMENTS" \
  "$APP/Contents/PlugIns/EnMaaSWidget.appex"
codesign --force --sign "$SIGNING_IDENTITY" \
  --entitlements "$APP_ENTITLEMENTS" \
  "$APP"

codesign --verify --deep --strict "$APP"
plutil -lint "$APP/Contents/Info.plist" \
  "$APP/Contents/PlugIns/EnMaaSWidget.appex/Contents/Info.plist"
lipo -info "$APP/Contents/MacOS/EnMaaSMenuBar"
lipo -info "$APP/Contents/PlugIns/EnMaaSWidget.appex/Contents/MacOS/EnMaaSWidget"

ditto -c -k --keepParent "$APP" "$ZIP"
SHA256="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
printf '%s  %s\n' "$SHA256" "$(basename "$ZIP")" > "$SHA256SUMS"

printf 'Built %s\n' "$APP"
printf 'Version %s\n' "$VERSION"
printf 'Archive %s\n' "$ZIP"
printf 'Checksums %s\n' "$SHA256SUMS"

if [[ -n "$INSTALL_DIR" ]]; then
  INSTALLED_APP="$INSTALL_DIR/EnMaaSMenuBar.app"
  if [[ -e "$INSTALLED_APP" ]]; then
    printf 'Refusing to install over existing bundle: %s\n' "$INSTALLED_APP" >&2
    exit 1
  fi
  ditto "$APP" "$INSTALLED_APP"
  codesign --verify --deep --strict "$INSTALLED_APP"
  plutil -lint "$INSTALLED_APP/Contents/Info.plist" \
    "$INSTALLED_APP/Contents/PlugIns/EnMaaSWidget.appex/Contents/Info.plist"
  printf 'Installed %s\n' "$INSTALLED_APP"
fi
