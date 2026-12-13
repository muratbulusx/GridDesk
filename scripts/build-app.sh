#!/usr/bin/env bash
# Builds dist/GridDesk.app and dist/GridDesk-<version>.zip from the SwiftPM package.
#
# Usage: scripts/build-app.sh [--universal] [--debug]
#   --universal   build a universal binary (arm64 + x86_64)
#   --debug       build the debug configuration instead of release
#
# Environment:
#   CODESIGN_IDENTITY   signing identity (default: "-" = ad-hoc)
#   BUILD_NUMBER        CFBundleVersion (default: the version from VERSION)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="GridDesk"
CONFIG="release"
UNIVERSAL=0
ARCH_ARGS=()

usage() {
    sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --universal) UNIVERSAL=1; ARCH_ARGS=(--arch arm64 --arch x86_64) ;;
        --debug) CONFIG="debug" ;;
        -h|--help) usage; exit 0 ;;
        *) echo "error: unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

if [[ ! -f VERSION ]]; then
    echo "error: VERSION file not found at $ROOT/VERSION" >&2
    exit 1
fi
VERSION="$(tr -d '[:space:]' < VERSION)"
BUILD="${BUILD_NUMBER:-$VERSION}"
IDENTITY="${CODESIGN_IDENTITY:--}"

DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"
ZIP="$DIST/$APP_NAME-$VERSION.zip"

if [[ $UNIVERSAL -eq 1 ]]; then ARCH_LABEL="universal"; else ARCH_LABEL="$(uname -m)"; fi
echo "==> Building $APP_NAME $VERSION ($CONFIG, $ARCH_LABEL)"
# "${ARR[@]+...}" keeps `set -u` happy on bash 3.2 when the array is empty.
swift build -c "$CONFIG" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"}
BIN_DIR="$(swift build -c "$CONFIG" ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --show-bin-path)"
BINARY="$BIN_DIR/$APP_NAME"
if [[ ! -x "$BINARY" ]]; then
    echo "error: built binary not found at $BINARY" >&2
    exit 1
fi

if [[ ! -f Resources/AppIcon.icns ]]; then
    echo "==> Generating Resources/AppIcon.icns"
    swift scripts/make-icon.swift --icns Resources/AppIcon.icns
fi

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BINARY" "$APP/Contents/MacOS/$APP_NAME"
chmod 755 "$APP/Contents/MacOS/$APP_NAME"

sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD/g" \
    scripts/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" > /dev/null
printf 'APPL????' > "$APP/Contents/PkgInfo"

cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

shopt -s nullglob
for lproj in Resources/*.lproj; do
    [[ -d "$lproj" ]] || continue
    ditto "$lproj" "$APP/Contents/Resources/$(basename "$lproj")"
done
shopt -u nullglob

# Extended attributes (e.g. com.apple.FinderInfo) make codesign fail.
xattr -cr "$APP"

echo "==> Signing (identity: $IDENTITY)"
if [[ "$IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - "$APP"
else
    codesign --force --deep --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"

echo "==> Zipping $ZIP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "Done:"
echo "  $APP"
echo "  $ZIP"
lipo -info "$APP/Contents/MacOS/$APP_NAME" 2>/dev/null || true
