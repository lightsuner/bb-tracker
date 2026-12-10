#!/bin/bash
# Сборка BBTracker для iPhone и установка на подключённый телефон.
#   ./scripts/install-ios.sh
# Нужно один раз: Xcode → Settings → Accounts → ваш Apple ID.
# Команда — Personal Team вашего Apple ID (или выбранная в проекте); другую можно задать: BBTRACKER_TEAM=XXXXXXXXXX.
# Телефон — первый сопряжённый iPhone; другой: BBTRACKER_DEVICE=<имя или id из `xcrun devicectl list devices`>.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Команда разработчика: BBTRACKER_TEAM → выбранная в проекте (BBTrackerPhone → Signing & Capabilities → Team)
# → Personal Team вашего Apple ID из Xcode. Команды компаний сами не выбираются: только через BBTRACKER_TEAM.
TEAM="${BBTRACKER_TEAM:-}"
if [[ -z "$TEAM" ]]; then
    TEAM="$(sed -nE 's/.*DEVELOPMENT_TEAM = ([A-Z0-9]{10});.*/\1/p' iOS/BBTracker.xcodeproj/project.pbxproj | head -1)"
fi
if [[ -z "$TEAM" ]]; then
    defaults export com.apple.dt.Xcode "$TMP/xcode.plist" 2>/dev/null || true
    TEAM="$(python3 -I - "$TMP/xcode.plist" <<'EOF'
import plistlib, sys
try:
    prefs = plistlib.load(open(sys.argv[1], "rb"))
except Exception:
    sys.exit(0)
# Ключ зависит от версии Xcode.
teams = [t for key in ("IDEProvisioningTeamByIdentifier", "IDEProvisioningTeams")
         for ts in prefs.get(key, {}).values() for t in ts if t.get("teamID")]
personal = [t for t in teams if t.get("isFreeProvisioningTeam") or t.get("teamType") == "Personal Team"]
print(personal[0]["teamID"] if personal else "")
EOF
)"
fi
if [[ -z "$TEAM" ]]; then
    echo "No development team. Add your Apple ID in Xcode → Settings → Accounts" >&2
    echo "or set the team: BBTRACKER_TEAM=XXXXXXXXXX ./scripts/install-ios.sh" >&2
    exit 1
fi

# Телефон.
xcrun devicectl list devices --json-output "$TMP/devices.json" >/dev/null
read -r DEVICE_ID UDID NAME < <(python3 -I - "$TMP/devices.json" "${BBTRACKER_DEVICE:-}" <<'EOF'
import json, sys
wanted = sys.argv[2]
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    hw, props = d["hardwareProperties"], d["deviceProperties"]
    if hw.get("platform") != "iOS" or d["connectionProperties"].get("pairingState") != "paired":
        continue
    if wanted and wanted not in (d["identifier"], hw.get("udid"), props.get("name")):
        continue
    print(d["identifier"], hw.get("udid"), props.get("name", "iPhone").replace(" ", "_"))
    break
EOF
)
if [[ -z "${DEVICE_ID:-}" ]]; then
    echo "No paired iPhone: connect the phone with a cable and trust this Mac." >&2
    exit 1
fi
echo "== Building for $NAME (team $TEAM)"

DERIVED=.build/xcode-phone-device
xcodebuild build -quiet \
    -project iOS/BBTracker.xcodeproj \
    -scheme BBTrackerPhone \
    -configuration Release \
    -destination "id=$UDID" \
    -derivedDataPath "$DERIVED" \
    -allowProvisioningUpdates \
    DEVELOPMENT_TEAM="$TEAM"

APP="$DERIVED/Build/Products/Release-iphoneos/BBTrackerPhone.app"
echo "== Installing"
xcrun devicectl device install app --device "$DEVICE_ID" "$APP"
echo "== Launching"
if ! xcrun devicectl device process launch --device "$DEVICE_ID" com.turretlabs.bbtracker; then
    echo "The app did not launch. With a free Apple ID, trust the developer on the phone once:" >&2
    echo "Settings → General → VPN & Device Management → your Apple ID → Trust." >&2
    exit 1
fi
