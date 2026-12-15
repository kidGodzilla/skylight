#!/bin/zsh
# Xcode build phase: puts the demo apps, and in Release the model server, inside Skylight.app.
set -euo pipefail
APP="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH"
DEMO="$APP/Helpers/Skylight Demo.app/Contents"
ID="${EXPANDED_CODE_SIGN_IDENTITY:--}"
OPTIONS=(--force --sign "$ID")
[[ "${ENABLE_HARDENED_RUNTIME:-NO}" == YES ]] && OPTIONS+=(--options runtime)
[[ "${SKYLIGHT_TIMESTAMP:-NO}" == YES ]] && OPTIONS+=(--timestamp)

rm -rf "$APP/Helpers" "$APP/Resources/sushi"
mkdir -p "$DEMO/MacOS" "$DEMO/Resources/apps"
xcrun swiftc -O -swift-version 5 -target "arm64-apple-macos$MACOSX_DEPLOYMENT_TARGET" -sdk "$SDKROOT" "$SRCROOT/companion/main.swift" -o "$DEMO/MacOS/Skylight Demo"
cp -R "$SRCROOT"/demo/{calendar,charts,mail,music,shader,kit.js,kit.css} "$DEMO/Resources/apps/"
[[ -f "$APP/Resources/AppIcon.icns" ]] && cp "$APP/Resources/AppIcon.icns" "$DEMO/Resources/"
cat > "$DEMO/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$PRODUCT_BUNDLE_IDENTIFIER.demo</string>
  <key>CFBundleName</key><string>Skylight Demo</string>
  <key>CFBundleExecutable</key><string>Skylight Demo</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$MARKETING_VERSION</string>
  <key>CFBundleVersion</key><string>$CURRENT_PROJECT_VERSION</string>
  <key>LSMinimumSystemVersion</key><string>$MACOSX_DEPLOYMENT_TARGET</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign "${OPTIONS[@]}" "$APP/Helpers/Skylight Demo.app"

if [[ "$CONFIGURATION" == Release ]]; then
  FROM="${SUSHI_DIR:-/opt/homebrew/opt/sushi}"
  [[ -x "$FROM/libexec/sushi" ]] || { echo "error: sushi not found. Run: brew install beamivalice/tap/sushi"; exit 1 }
  mkdir -p "$APP/Resources/sushi"
  cp -RL "$FROM/libexec/sushi" "$FROM/libexec/lib" "$FROM"/{LICENSE,LICENSE-APACHE-2.0,NOTICE} "$APP/Resources/sushi/"
  [[ -f "$FROM/libexec/guest.json" ]] && cp "$FROM/libexec/guest.json" "$APP/Resources/sushi/"
  xattr -cr "$APP/Resources/sushi"
  chmod -R u+w "$APP/Resources/sushi"
  for f in "$APP"/Resources/sushi/lib/*.dylib; do codesign "${OPTIONS[@]}" "$f"; done
  # Without a team, the hardened runtime would refuse sushi's own libraries.
  if [[ "$ID" == - ]]; then codesign "${OPTIONS[@]}" --entitlements "$SRCROOT/package/unsigned.entitlements" "$APP/Resources/sushi/sushi"
  else codesign "${OPTIONS[@]}" "$APP/Resources/sushi/sushi"; fi
fi
