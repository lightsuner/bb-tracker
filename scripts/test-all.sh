#!/bin/bash
# Тесты на macOS и в симуляторе iOS.
# Нужен Xcode с платформой iOS (Xcode → Settings → Components).
#   ./scripts/test-all.sh          # всё
#   ./scripts/test-all.sh mac      # пакет на macOS
#   ./scripts/test-all.sh ios      # пакет в симуляторе iOS
#   ./scripts/test-all.sh phone    # приложение для iPhone: Keychain в приложении и UI-тесты (~3 мин)
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
WHAT="${1:-all}"

if [[ "$WHAT" == all || "$WHAT" == mac ]]; then
    echo "== macOS"
    swift test
fi

if [[ "$WHAT" == all || "$WHAT" == ios || "$WHAT" == phone ]]; then
    # Первый доступный iPhone-симулятор, если не задан SIMULATOR.
    SIM="${SIMULATOR:-$(xcrun simctl list devices available | sed -nE 's/^ +(iPhone[^(]*[^ (]) \(.*/\1/p' | head -1)}"
    if [[ -z "$SIM" ]]; then
        echo "No iPhone simulator: install the iOS platform in Xcode → Settings → Components." >&2
        exit 1
    fi
fi

if [[ "$WHAT" == all || "$WHAT" == ios ]]; then
    echo "== iOS Simulator: $SIM"
    # Тесты Keychain там пропускаются (↷): без приложения-хозяина нет прав на Keychain.
    xcodebuild test \
        -scheme BBTracker-Package \
        -destination "platform=iOS Simulator,name=$SIM" \
        -derivedDataPath .build/xcode-ios 2>&1 \
        | grep -E '✘|↷|Test run with|error:|\*\* TEST'
fi

if [[ "$WHAT" == all || "$WHAT" == phone ]]; then
    echo "== iPhone app: $SIM"
    xcodebuild test \
        -project iOS/BBTracker.xcodeproj \
        -scheme BBTrackerPhone \
        -destination "platform=iOS Simulator,name=$SIM" \
        -derivedDataPath .build/xcode-phone 2>&1 \
        | grep -E '✘|↷|Test run with|Test Case .*(passed|failed)|error:|\*\* TEST'
fi
