#!/bin/bash
# Собирает «build/BB Tracker.app» (внутреннее имя проекта — BBTracker) — Universal (Apple Silicon + Intel), macOS 13+.
# Работает и с Xcode, и только с Command Line Tools.
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
APP="$ROOT/build/BB Tracker.app"
VERSION="${VERSION:-0.1.0}"

build_arch() {
    swift build -c release --product BBTracker --triple "$1-apple-macosx13.0" --scratch-path "$ROOT/.build/$1" >&2
    echo "$ROOT/.build/$1/release/BBTracker"
}

echo "→ arm64" >&2
ARM=$(build_arch arm64)
echo "→ x86_64" >&2
X86=$(build_arch x86_64)

if [ ! -f "$ROOT/Resources/AppIcon.icns" ]; then
    echo "→ icon" >&2
    swift "$ROOT/scripts/make-icon.swift" "$ROOT/Resources" >&2
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Исполняемый файл называется как приложение: это имя macOS показывает в запросе доступа к Keychain
# («BB Tracker хочет использовать…») и в «Мониторинге системы».
lipo -create "$ARM" "$X86" -output "$APP/Contents/MacOS/BB Tracker"
# Убираем отладочные символы: бинарник меньше, меньше памяти на загрузку.
strip -x "$APP/Contents/MacOS/BB Tracker"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.turretlabs.bbtracker</string>
    <key>CFBundleName</key><string>BB Tracker</string>
    <key>CFBundleDisplayName</key><string>BB Tracker</string>
    <key>CFBundleExecutable</key><string>BB Tracker</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <!-- По умолчанию только строка меню; в Dock появляется, пока открыто окно -->
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <!-- Языки интерфейса (тексты — в коде, BBTrackerCore/Localization.swift): системные кнопки и меню
         берутся на языке системы, если он есть в списке, иначе на английском. -->
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>ru</string></array>
</dict>
</plist>
PLIST

# Подпись. По умолчанию — локальный сертификат «BBTracker Local Signing» из Keychain (если есть;
# созданный раньше «BBBar Local Signing» тоже подходит):
# подпись стабильна, но без Team ID Keychain всё равно один раз спрашивает доступ после каждой пересборки
# (запись привязана к cdhash сборки). Без запроса — только подпись с Team ID (Apple Development).
# Без сертификата — ad-hoc. Для раздачи другим нужна подпись Developer ID + нотаризация.
if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY="BBTracker Local Signing"
    if ! security find-certificate -c "$SIGN_IDENTITY" >/dev/null 2>&1 \
        && security find-certificate -c "BBBar Local Signing" >/dev/null 2>&1; then
        SIGN_IDENTITY="BBBar Local Signing"
    fi
fi
if security find-certificate -c "$SIGN_IDENTITY" >/dev/null 2>&1; then
    codesign --force --sign "$SIGN_IDENTITY" --options runtime "$APP"
    echo "Signature: $SIGN_IDENTITY" >&2
else
    codesign --force --sign - --options runtime "$APP"
    echo "Signature: ad-hoc (certificate \"${SIGN_IDENTITY}\" not found)" >&2
fi

echo "Done: $APP" >&2
lipo -archs "$APP/Contents/MacOS/BB Tracker" >&2
