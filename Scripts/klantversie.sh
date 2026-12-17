#!/bin/zsh
# Klantversie van Zwoegbank (Mac): archiveren in configuratie Klant, exporteren met Developer ID, notariseren en
# nieten. Alleen op de Mac van de eigenaar: ondertekenen gaat met het Developer ID-certificaat in zijn sleutelhanger,
# notariseren met een opgeslagen notarytool-profiel. Eenmalig vooraf:
#   ./Scripts/licentie.sh sleutelpaar      en de getoonde regel LICENTIE_SLEUTEL in Config/Local.xcconfig zetten
#   xcrun notarytool store-credentials zwoegbank-notaris --apple-id <apple-id> --team-id <team>
# Uit: build-klant/Zwoegbank.zip (genotariseerd en geniet), om naar de klant te sturen met de licentiesleutel.
set -euo pipefail
cd "${0:A:h}/.."
PROFIEL="${NOTARIS_PROFIEL:-zwoegbank-notaris}"
UIT=build-klant

grep -Eq '^LICENTIE_SLEUTEL *= *[A-Za-z0-9_-]{43} *$' Config/Local.xcconfig || {
    echo "LICENTIE_SLEUTEL ontbreekt in Config/Local.xcconfig: eerst ./Scripts/licentie.sh sleutelpaar" >&2; exit 1; }
TEAM=$(sed -nE 's/^DEVELOPMENT_TEAM *= *([A-Z0-9]+).*/\1/p' Config/Local.xcconfig)
[[ -n "$TEAM" ]] || { echo "DEVELOPMENT_TEAM ontbreekt in Config/Local.xcconfig" >&2; exit 1; }
# De verbeteringen van main moeten mee (zonder netwerk slaat de controle over).
if git fetch -q origin main 2>/dev/null && ! git merge-base --is-ancestor origin/main HEAD; then
    echo "Deze checkout mist commits van origin/main: eerst main erin halen (git pull of rebase)." >&2; exit 1
fi

rm -rf "$UIT"; mkdir -p "$UIT"
xcodegen generate --quiet
# De rechten van de klantversie hier (XcodeGen zet per configuratie altijd die van project.yml).
xcodebuild archive -project Werkbank.xcodeproj -scheme Werkbank-macOS -configuration Klant \
    -destination 'generic/platform=macOS' -archivePath "$UIT/Zwoegbank.xcarchive" -allowProvisioningUpdates -quiet \
    CODE_SIGN_ENTITLEMENTS=macOS/Klant.entitlements

cat > "$UIT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>developer-id</string>
    <key>signingStyle</key><string>automatic</string>
    <key>teamID</key><string>$TEAM</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$UIT/Zwoegbank.xcarchive" -exportPath "$UIT/export" \
    -exportOptionsPlist "$UIT/ExportOptions.plist" -allowProvisioningUpdates -quiet
APP="$UIT/export/Zwoegbank.app"

# Controles vóór het notariseren: Developer ID, geldige handtekening, geen iCloud-rechten, licentiesleutel aanwezig.
codesign --verify --strict --deep "$APP"
codesign -dv "$APP" 2>&1 | grep -q 'Authority=Developer ID Application' || { echo "Niet met Developer ID ondertekend" >&2; exit 1; }
if codesign -d --entitlements - "$APP" 2>/dev/null | grep -qi icloud; then echo "iCloud-rechten in de klantversie" >&2; exit 1; fi
[[ -n "$(/usr/libexec/PlistBuddy -c 'Print :LicentieSleutel' "$APP/Contents/Info.plist" 2>/dev/null)" ]] || {
    echo "Geen LicentieSleutel in de Info.plist" >&2; exit 1; }

ditto -c -k --keepParent "$APP" "$UIT/notariseren.zip"
xcrun notarytool submit "$UIT/notariseren.zip" --keychain-profile "$PROFIEL" --wait
# Nieten mislukt als Apple de app niet heeft goedgekeurd (log: xcrun notarytool log <id> --keychain-profile …).
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose "$APP"
rm "$UIT/notariseren.zip"
ditto -c -k --keepParent "$APP" "$UIT/Zwoegbank.zip"
echo "Klaar: $UIT/Zwoegbank.zip"
