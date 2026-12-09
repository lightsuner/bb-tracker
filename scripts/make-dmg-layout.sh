#!/bin/bash
# Готовит оформление окна образа диска: Resources/dmg/background.tiff (фон со стрелкой, 1x + 2x)
# и Resources/dmg/DS_Store (размер окна, иконки 128, их места, ссылка на фон).
# Запускать локально, только когда меняется оформление: нужен Finder (и разрешение управлять им).
# Релиз (make-dmg.sh) Finder не трогает — только кладёт эти два файла в образ.
# Ссылка на фон в DS_Store привязана к имени тома «BB Tracker» — в make-dmg.sh оно то же.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="Resources/dmg"
VOLUME="BB Tracker"
mkdir -p "$OUT"
[ -d "/Volumes/$VOLUME" ] && { echo "Eject the \"$VOLUME\" volume and run again" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'hdiutil detach -quiet "/Volumes/$VOLUME" 2>/dev/null || true; rm -rf "$TMP"' EXIT

swift scripts/make-dmg-background.swift "$TMP"
tiffutil -cathidpicheck "$TMP/background.png" "$TMP/background@2x.png" -out "$TMP/background.tiff" 2>/dev/null
tiffutil -lzw "$TMP/background.tiff" -out "$OUT/background.tiff" 2>/dev/null

# Черновой том: те же имена, что в настоящем образе (Finder запоминает места по именам).
mkdir -p "$TMP/stage/.background" "$TMP/stage/BB Tracker.app"
cp "$OUT/background.tiff" "$TMP/stage/.background/background.tiff"
ln -s /Applications "$TMP/stage/Applications"
hdiutil create -volname "$VOLUME" -srcfolder "$TMP/stage" -fs HFS+ -format UDRW -ov "$TMP/layout.dmg" >/dev/null
hdiutil attach -nobrowse -noautoopen "$TMP/layout.dmg" >/dev/null

# Окно 640×400 (плюс заголовок); центры иконок — как в make-dmg-background.swift.
osascript <<EOF
tell application "Finder"
    tell disk "$VOLUME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 840, 548}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 128
        set text size of opts to 13
        set background picture of opts to file ".background:background.tiff"
        set position of item "BB Tracker.app" of container window to {170, 190}
        set position of item "Applications" of container window to {470, 190}
        update without registering applications
        delay 2
        close
    end tell
end tell
EOF
sync
sleep 2
cp "/Volumes/$VOLUME/.DS_Store" "$OUT/DS_Store"
echo "Done: $OUT/background.tiff, $OUT/DS_Store"
