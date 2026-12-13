#!/usr/bin/env bash
# Builds GridDesk, installs it into /Applications (or ~/Applications) and launches it.
#
# Usage: scripts/install.sh [build-app.sh options, e.g. --universal]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="GridDesk"

"$ROOT/scripts/build-app.sh" "$@"

SRC="$ROOT/dist/$APP_NAME.app"
if [[ ! -d "$SRC" ]]; then
    echo "error: $SRC was not built" >&2
    exit 1
fi

# Quit a running copy. Quitting normally lets GridDesk restore Finder's icons itself.
if pgrep -x "$APP_NAME" > /dev/null 2>&1; then
    echo "==> Quitting running $APP_NAME"
    osascript -e "quit app \"$APP_NAME\"" > /dev/null 2>&1 || true
    for _ in $(seq 1 20); do
        pgrep -x "$APP_NAME" > /dev/null 2>&1 || break
        sleep 0.25
    done
    if pgrep -x "$APP_NAME" > /dev/null 2>&1; then
        pkill -x "$APP_NAME" || true
        sleep 1
    fi
fi

if [[ -w /Applications ]]; then
    DEST_DIR="/Applications"
else
    DEST_DIR="$HOME/Applications"
    mkdir -p "$DEST_DIR"
    echo "note: /Applications is not writable, installing to $DEST_DIR"
fi
DEST="$DEST_DIR/$APP_NAME.app"

echo "==> Installing to $DEST"
rm -rf "$DEST"
ditto "$SRC" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2> /dev/null || true

echo "==> Launching $APP_NAME"
open "$DEST"
echo "Installed $DEST"
