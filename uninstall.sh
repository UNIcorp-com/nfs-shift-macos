#!/bin/bash
set -euo pipefail

APP_NAME="Need for Speed SHIFT.app"
REMOVED=0

for root in "/Applications" "$HOME/Applications"; do
    target="$root/$APP_NAME"
    if [ -d "$target" ]; then
        rm -rf "$target"
        echo "Removed: $target"
        REMOVED=1
    fi
done

if [ "$REMOVED" -eq 0 ]; then
    echo "Nothing to remove ($APP_NAME not found in /Applications or ~/Applications)."
else
    echo "Game files (SHIFT.exe) and savegames were preserved."
fi
