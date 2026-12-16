#!/bin/zsh
# Haalt de nieuwste versie op, genereert het project, bouwt Zwoegbank (macOS, Debug) en start de nieuwe build.
# Gebruik vanuit de map werkbank:  ./Scripts/update-and-run.sh
set -euo pipefail
cd "$(dirname "$0")/.."

echo "› Ophalen…"
git pull --ff-only origin main

echo "› Project genereren…"
if command -v xcodegen >/dev/null; then
    xcodegen generate --quiet
elif [ -x xcodegen/bin/xcodegen ]; then
    ./xcodegen/bin/xcodegen generate --quiet
else
    echo "XcodeGen ontbreekt: brew install xcodegen" >&2; exit 1
fi

# Draait Zwoegbank (of nog de oude Werkbank), dan eerst netjes afsluiten (en zo nodig hard).
for name in Zwoegbank Werkbank; do
    if pgrep -x "$name" >/dev/null; then
        echo "› $name afsluiten…"
        osascript -e "tell application \"$name\" to quit" >/dev/null 2>&1 || true
        for _ in {1..20}; do pgrep -x "$name" >/dev/null || break; sleep 0.25; done
        pkill -x "$name" 2>/dev/null || true
    fi
done

echo "› Bouwen (dat duurt even)…"
# -allowProvisioningUpdates: Xcode werkt het ondertekeningsprofiel bij als de app nieuwe rechten krijgt (bijv. iCloud Drive).
xcodebuild -project Werkbank.xcodeproj -scheme Werkbank-macOS -configuration Debug \
    -derivedDataPath DerivedData -allowProvisioningUpdates -quiet build

# Het icoon in het Dock (ook als de app dicht is) komt uit een cache van macOS: opnieuw laten inlezen, anders blijft
# een oud icoon staan.
touch DerivedData/Build/Products/Debug/Zwoegbank.app
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f \
  DerivedData/Build/Products/Debug/Zwoegbank.app || true
echo "› Starten…"
open DerivedData/Build/Products/Debug/Zwoegbank.app
echo "Klaar: $(git log --oneline -1)"
