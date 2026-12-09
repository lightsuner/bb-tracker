#!/bin/bash
# Картинки для README (docs/images): окно приложения (светлое и тёмное), панель меню, экран и виджеты iPhone, на английском и русском.
# Только тестовые данные (BBTRACKER_MOCK=1), конец месяца (BBTRACKER_MOCK_DAY=31) — ваши точки и пароли не трогаются.
# Окно снимается по-настоящему через screencapture: нужно разрешение «Запись экрана» для терминала.
# iPhone — в симуляторе (SIMULATOR, по умолчанию iPhone 17 Pro); SKIP_IPHONE=1 — без него.
set -euo pipefail

cd "$(dirname "$0")/.."
OUT="docs/images"
TOOLS="scripts/screenshot-tools.swift"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT"

swift build >&2
BIN=".build/debug/BBTracker"
export BBTRACKER_MOCK=1 BBTRACKER_MOCK_DAY=31

for LANG_CODE in en ru; do
    # Панель меню: ImageRenderer не рисует кнопки, поэтому нижняя строка с кнопками обрезается.
    BBTRACKER_LANGUAGE=$LANG_CODE BBTRACKER_SNAPSHOT="$TMP/menu.png" "$BIN"
    swift "$TOOLS" crop "$TMP/menu.png" "$OUT/menu-$LANG_CODE.png" 576

    for THEME in light dark; do
        if [ "$THEME" = light ]; then APPEARANCE=(-NSRequiresAquaSystemAppearance YES); else APPEARANCE=(-AppleInterfaceStyle Dark); fi
        BBTRACKER_LANGUAGE=$LANG_CODE BBTRACKER_OPEN_WINDOW=main "$BIN" "${APPEARANCE[@]}" >/dev/null 2>&1 &
        PID=$!
        sleep 4
        WID=$(swift "$TOOLS" window-id "$PID")
        screencapture -o -x -l "$WID" "$TMP/window.png"
        kill "$PID"
        wait "$PID" 2>/dev/null || true
        swift "$TOOLS" crop "$TMP/window.png" "$OUT/window-$LANG_CODE-$THEME.png" 790
    done
done

# iPhone: сборка для симулятора, запуск в тестовом режиме, снимок экрана (верхняя часть, где карточки).
if [ "${SKIP_IPHONE:-}" != 1 ]; then
    export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
    SIM="${SIMULATOR:-iPhone 17 Pro}"
    xcodebuild -project iOS/BBTracker.xcodeproj -scheme BBTrackerPhone -configuration Debug \
        -destination "platform=iOS Simulator,name=$SIM" -derivedDataPath "$TMP/dd" build -quiet >&2
    PHONE_APP="$TMP/dd/Build/Products/Debug-iphonesimulator/BBTrackerPhone.app"
    BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$PHONE_APP/Info.plist")
    xcrun simctl boot "$SIM" 2>/dev/null || true
    xcrun simctl bootstatus "$SIM" -b >/dev/null
    xcrun simctl status_bar "$SIM" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
    xcrun simctl install "$SIM" "$PHONE_APP"
    for LANG_CODE in en ru; do
        for THEME in light dark; do
            xcrun simctl ui "$SIM" appearance "$THEME"
            xcrun simctl terminate "$SIM" "$BUNDLE_ID" 2>/dev/null || true
            SIMCTL_CHILD_BBTRACKER_MOCK=1 SIMCTL_CHILD_BBTRACKER_MOCK_DAY=31 SIMCTL_CHILD_BBTRACKER_LANGUAGE=$LANG_CODE \
                xcrun simctl launch "$SIM" "$BUNDLE_ID" >/dev/null
            sleep 4
            xcrun simctl io "$SIM" screenshot --type=png "$TMP/phone.png" 2>/dev/null
            swift "$TOOLS" crop "$TMP/phone.png" "$OUT/iphone-$LANG_CODE-$THEME.png" 1412

            # Виджеты (маленький и средний) на фоне домашнего экрана: тестовый экран WidgetGalleryView.
            xcrun simctl terminate "$SIM" "$BUNDLE_ID" 2>/dev/null || true
            SIMCTL_CHILD_BBTRACKER_MOCK=1 SIMCTL_CHILD_BBTRACKER_MOCK_DAY=31 SIMCTL_CHILD_BBTRACKER_LANGUAGE=$LANG_CODE \
                SIMCTL_CHILD_BBTRACKER_SNAPSHOT_VIEW=widgets xcrun simctl launch "$SIM" "$BUNDLE_ID" >/dev/null
            sleep 4
            xcrun simctl io "$SIM" screenshot --type=png "$TMP/widgets.png" 2>/dev/null
            swift "$TOOLS" crop "$TMP/widgets.png" "$OUT/iphone-widgets-$LANG_CODE-$THEME.png" 1412
        done
    done
    xcrun simctl terminate "$SIM" "$BUNDLE_ID" 2>/dev/null || true
    xcrun simctl uninstall "$SIM" "$BUNDLE_ID"
    xcrun simctl status_bar "$SIM" clear
fi

ls -la "$OUT" >&2
