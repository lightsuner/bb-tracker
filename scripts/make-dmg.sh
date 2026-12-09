#!/bin/bash
# Упаковывает «build/BB Tracker.app» в образ диска build/BB-Tracker-<версия>.dmg:
# внутри приложение и ярлык «Программы» — пользователь перетаскивает одно на другое.
# Оформление окна (фон со стрелкой, места иконок) — готовые Resources/dmg/background.tiff и DS_Store
# (делает scripts/make-dmg-layout.sh); Finder здесь не нужен, поэтому скрипт работает и в CI.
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
mkdir "$STAGE/.background"
cp Resources/dmg/background.tiff "$STAGE/.background/background.tiff"
cp Resources/dmg/DS_Store "$STAGE/.DS_Store"

rm -f "$DMG"
hdiutil create -volname "BB Tracker" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null 2>&1
echo "$DMG"
