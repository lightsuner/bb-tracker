#!/bin/bash
# Картинки для README (docs/images): окно приложения (светлое и тёмное) и панель меню, на английском и русском.
# Только тестовые данные (BBBAR_MOCK=1), конец месяца (BBBAR_MOCK_DAY=31) — ваши точки и пароли не трогаются.
# Окно снимается по-настоящему через screencapture: нужно разрешение «Запись экрана» для терминала.
set -euo pipefail

cd "$(dirname "$0")/.."
OUT="docs/images"
TOOLS="scripts/screenshot-tools.swift"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT"

swift build >&2
BIN=".build/debug/BBBar"
export BBBAR_MOCK=1 BBBAR_MOCK_DAY=31

for LANG_CODE in en ru; do
    # Панель меню: ImageRenderer не рисует кнопки, поэтому нижняя строка с кнопками обрезается.
    BBBAR_LANGUAGE=$LANG_CODE BBBAR_SNAPSHOT="$TMP/menu.png" "$BIN"
    swift "$TOOLS" crop "$TMP/menu.png" "$OUT/menu-$LANG_CODE.png" 576

    for THEME in light dark; do
        if [ "$THEME" = light ]; then APPEARANCE=(-NSRequiresAquaSystemAppearance YES); else APPEARANCE=(-AppleInterfaceStyle Dark); fi
        BBBAR_LANGUAGE=$LANG_CODE BBBAR_OPEN_WINDOW=main "$BIN" "${APPEARANCE[@]}" >/dev/null 2>&1 &
        PID=$!
        sleep 4
        WID=$(swift "$TOOLS" window-id "$PID")
        screencapture -o -x -l "$WID" "$TMP/window.png"
        kill "$PID"
        wait "$PID" 2>/dev/null || true
        swift "$TOOLS" crop "$TMP/window.png" "$OUT/window-$LANG_CODE-$THEME.png" 790
    done
done

ls -la "$OUT" >&2
