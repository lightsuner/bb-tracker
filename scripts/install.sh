#!/bin/bash
# Собирает BBBar и устанавливает в /Applications: закрывает запущенный BBBar, заменяет приложение и запускает его.
# Автозапуск при входе в систему переключится на установленную копию при первом запуске.
set -euo pipefail

cd "$(dirname "$0")/.."
DEST="${DEST:-/Applications/BBBar.app}"

./scripts/build-app.sh

# Закрываем любую запущенную копию (из build/ или из /Applications).
pkill -f 'BBBar.app/Contents/MacOS/BBBar' 2>/dev/null || true
sleep 1

rm -rf "$DEST"
ditto build/BBBar.app "$DEST"
echo "Installed: $DEST" >&2

open "$DEST"
