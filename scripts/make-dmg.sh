#!/bin/bash
# Упаковывает «build/BB Tracker.app» в образ диска build/BB-Tracker-<версия>.dmg:
# внутри приложение и ярлык «Программы» — пользователь перетаскивает одно на другое.
# Версия — из VERSION (как в build-app.sh), иначе из Info.plist приложения.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/BB Tracker.app"
[ -d "$APP" ] || { echo "No ${APP}: run ./scripts/build-app.sh first" >&2; exit 1; }
VERSION="${VERSION:-$(defaults read "$PWD/$APP/Contents/Info" CFBundleShortVersionString)}"
DMG="build/BB-Tracker-${VERSION}.dmg"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/BB Tracker.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname "BB Tracker" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null 2>&1
echo "$DMG"
