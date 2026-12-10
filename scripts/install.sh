#!/bin/bash
# Собирает приложение («BB Tracker.app», внутреннее имя проекта — BBTracker) и устанавливает в /Applications:
# закрывает запущенную копию, заменяет приложение и запускает его.
# Автозапуск при входе в систему переключится на установленную копию при первом запуске.
set -euo pipefail

cd "$(dirname "$0")/.."
DEST="${DEST:-/Applications/BB Tracker.app}"
# Так приложение называлось раньше; после установки под новым именем старую копию убираем.
LEGACY="/Applications/BBBar.app"

./scripts/build-app.sh

# Закрываем любую запущенную копию (из build/ или из /Applications, под старым или новым именем).
pkill -f '\.app/Contents/MacOS/(BB Tracker|BBTracker|BBBar)$' 2>/dev/null || true
sleep 1

rm -rf "$DEST"
ditto "build/BB Tracker.app" "$DEST"
if [ "$DEST" != "$LEGACY" ] && [ -d "$LEGACY" ] \
    && [ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$LEGACY/Contents/Info.plist" 2>/dev/null)" = "com.turretlabs.bbbar" ]; then
    rm -rf "$LEGACY"
    echo "Removed the old copy: $LEGACY" >&2
fi
echo "Installed: $DEST" >&2

open "$DEST"
