#!/bin/zsh
# Builds build/Skylight.dmg.
#   package/release.sh                                  for this Mac or testers, not notarized
#   SIGN="Developer ID Application: Name (TEAM)" NOTARY=profile package/release.sh   for everyone
#   XCODE_TEAM=TEAMID package/release.sh                for everyone, signed and notarized with the account in Xcode's settings
#                                                       run it again with RESUME=1 if Apple takes too long
# Set TEAM too if the certificate name doesn't end in your team ID, as with Apple Development.
# It never picks a certificate by itself. NOTARY is a profile saved with: xcrun notarytool store-credentials
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=build; APP="$OUT/dd/Build/Products/Release/Skylight.app"; DMG="$OUT/Skylight.dmg"
SIGN="${SIGN:--}"; NOTARY="${NOTARY:-}"
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
pack() {  # app
  mkdir "$STAGE/dmg"; ditto "$1" "$STAGE/dmg/Skylight.app"; ln -s /Applications "$STAGE/dmg/Applications"
  rm -f "$DMG"; hdiutil create -volname Skylight -srcfolder "$STAGE/dmg" -fs APFS -format ULFO -quiet "$DMG"
}
if [[ -n "${XCODE_TEAM:-}" ]]; then
  mkdir -p "$OUT"; A="$OUT/Skylight.xcarchive"  # Kept, so RESUME can pick it up
  if [[ -z "${RESUME:-}" ]]; then
  rm -rf "$A"
  xcodebuild archive -project Skylite.xcodeproj -scheme Skylight -configuration Release -derivedDataPath "$OUT/dd" -archivePath "$A" \
    "DEVELOPMENT_TEAM=$XCODE_TEAM" ENABLE_HARDENED_RUNTIME=YES -quiet
  plutil -create xml1 "$STAGE/o.plist"
  for kv in method:developer-id signingStyle:automatic destination:upload "teamID:$XCODE_TEAM"; do plutil -insert "${kv%%:*}" -string "${kv#*:}" "$STAGE/o.plist"; done
  xcodebuild -exportArchive -archivePath "$A" -exportOptionsPlist "$STAGE/o.plist" -exportPath "$STAGE/sent" -allowProvisioningUpdates
  fi
  echo "Waiting for Apple to notarize it"
  # The archive keeps the signed copy. Stapling works once Apple approves it, and needs no sign-in.
  APP="$STAGE/Skylight.app"; ditto "$A"/Submissions/*/Skylight.app "$APP"
  for i in {1..480}; do
    if xcrun stapler staple -q "$APP"; then break; fi
    if (( i == 480 )); then echo "Not approved yet. Open $A to see it in Xcode's Organizer, or run this again with RESUME=1."; exit 1; fi
    sleep 30
  done
  codesign --verify --deep --strict "$APP"; xcrun stapler validate -q "$APP"; spctl --assess --type execute -v "$APP"
  pack "$APP"; echo "$DMG $(du -h "$DMG" | cut -f1)"; exit
fi
FLAGS=(CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=$SIGN" ENABLE_HARDENED_RUNTIME=YES CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO)
if [[ "$SIGN" == - ]]; then FLAGS+=(DEVELOPMENT_TEAM=)
else
  FLAGS+=("DEVELOPMENT_TEAM=${TEAM:-${${SIGN##*\(}%\)}}" SKYLIGHT_TIMESTAMP=YES OTHER_CODE_SIGN_FLAGS=--timestamp)
fi
mkdir -p "$OUT"
xcodebuild -project Skylite.xcodeproj -scheme Skylight -configuration Release -derivedDataPath "$OUT/dd" "${FLAGS[@]}" clean build -quiet  # Clean: a reused app keeps its old seal around newly signed parts
codesign --verify --deep --strict "$APP"
pack "$APP"
if [[ "$SIGN" != - ]]; then codesign --sign "$SIGN" --timestamp "$DMG"; fi
if [[ -n "$NOTARY" ]]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY" --wait
  xcrun stapler staple "$DMG"
else echo "Not notarized: other Macs will block it until you allow it in System Settings, Privacy & Security."; fi
echo "$DMG $(du -h "$DMG" | cut -f1)"
