#!/usr/bin/env bash
# Removes GridDesk, its settings and saved layout, and makes sure Finder's desktop icons are back.
#
# Usage: scripts/uninstall.sh
set -euo pipefail

APP_NAME="GridDesk"
BUNDLE_ID="io.github.muratbulusx.GridDesk"

# 1. Quit GridDesk (a normal quit restores Finder's icons on its own).
if pgrep -x "$APP_NAME" > /dev/null 2>&1; then
    echo "==> Quitting $APP_NAME"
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

# 2. Restore Finder's desktop icons if they are still hidden.
if [[ "$(defaults read com.apple.finder CreateDesktop 2> /dev/null || true)" == "0" ]]; then
    echo "==> Restoring Finder desktop icons"
    defaults delete com.apple.finder CreateDesktop
    killall Finder || true
else
    echo "Finder desktop icons are already visible."
fi

# 3. Remove the app.
removed_app=0
for dir in "/Applications" "$HOME/Applications"; do
    if [[ -d "$dir/$APP_NAME.app" ]]; then
        echo "==> Removing $dir/$APP_NAME.app"
        rm -rf "$dir/$APP_NAME.app"
        removed_app=1
    fi
done
[[ $removed_app -eq 1 ]] || echo "No installed $APP_NAME.app found."

# 4. Remove saved layout and preferences.
SUPPORT="$HOME/Library/Application Support/$APP_NAME"
if [[ -d "$SUPPORT" ]]; then
    echo "==> Removing $SUPPORT"
    rm -rf "$SUPPORT"
fi
if defaults read "$BUNDLE_ID" > /dev/null 2>&1; then
    echo "==> Removing preferences ($BUNDLE_ID)"
    defaults delete "$BUNDLE_ID" || true
fi

# 5. The permission to keep the Mac awake with the lid closed.
LID_RULE="/etc/sudoers.d/griddesk-lid"
if [[ -e "$LID_RULE" ]]; then
    echo "==> Removing $LID_RULE (needs your password)"
    sudo /usr/bin/pmset disablesleep 0 || true
    sudo rm -f "$LID_RULE"
fi

# 6. Login item: registered via SMAppService, macOS drops it once the app is gone.
echo
echo "If \"Launch at login\" was on, check System Settings > General > Login Items"
echo "and remove any leftover $APP_NAME entry."
echo "$APP_NAME has been uninstalled."
