#!/bin/zsh
# Builds build/Skylight.dmg.
#   package/release.sh                                  for this Mac or testers, not notarized
#   SIGN="Developer ID Application: Name (TEAM)" NOTARY=profile package/release.sh   for everyone
# Set TEAM too if the certificate name doesn't end in your team ID, as with Apple Development.
# It never picks a certificate by itself. NOTARY is a profile saved with: xcrun notarytool store-credentials
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=build; APP="$OUT/dd/Build/Products/Release/Skylight.app"; DMG="$OUT/Skylight.dmg"
SIGN="${SIGN:--}"; NOTARY="${NOTARY:-}"
FLAGS=(CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=$SIGN" ENABLE_HARDENED_RUNTIME=YES CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO)
if [[ "$SIGN" == - ]]; then FLAGS+=(DEVELOPMENT_TEAM=)
else
  FLAGS+=("DEVELOPMENT_TEAM=${TEAM:-${${SIGN##*\(}%\)}}" SKYLIGHT_TIMESTAMP=YES OTHER_CODE_SIGN_FLAGS=--timestamp)
fi
mkdir -p "$OUT"
xcodebuild -project Skylite.xcodeproj -scheme Skylight -configuration Release -derivedDataPath "$OUT/dd" "${FLAGS[@]}" build -quiet
codesign --verify --deep --strict "$APP"
STAGE=$(mktemp -d); trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname Skylight -srcfolder "$STAGE" -fs APFS -format ULFO -quiet "$DMG"
if [[ "$SIGN" != - ]]; then codesign --sign "$SIGN" --timestamp "$DMG"; fi
if [[ -n "$NOTARY" ]]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY" --wait
  xcrun stapler staple "$DMG"
else echo "Not notarized: other Macs will block it until you allow it in System Settings, Privacy & Security."; fi
echo "$DMG $(du -h "$DMG" | cut -f1)"
