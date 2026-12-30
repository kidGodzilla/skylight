#!/bin/zsh
# Builds "${GAZE_OUT:-build/Gaze Test.app}". Its numbers go to build/gaze.
set -e
cd "${0:A:h}/../.."; A="${GAZE_OUT:-build/Gaze Test.app}"; mkdir -p "$A/Contents/MacOS"
swiftc -O -parse-as-library -swift-version 5 Skylite/Eyes.swift Skylite/Nods.swift experiments/gaze/Gaze.swift -o "$A/Contents/MacOS/Gaze"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>Gaze</string><key>CFBundleIdentifier</key><string>com.jamesfuthey.gazetest</string><key>CFBundleName</key><string>Gaze Test</string><key>CFBundlePackageType</key><string>APPL</string><key>LSMinimumSystemVersion</key><string>26.0</string><key>NSMotionUsageDescription</key><string>To notice nods and shakes from your AirPods.</string><key>NSCameraUsageDescription</key><string>To measure where your eyes point. Pictures are never saved.</string></dict></plist>
P
# One lasting identity, so macOS asks for the camera only once
codesign -fs "Developer ID Application" --timestamp=none "$A" 2>/dev/null || codesign -fs - "$A"
