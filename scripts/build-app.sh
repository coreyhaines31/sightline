#!/bin/bash
# Builds dist/Sightline.app. Set SIGN_IDENTITY to sign with a certificate instead of ad hoc.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64 --arch x86_64
app=dist/Sightline.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Sightline" "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Sightline</string>
  <key>CFBundleIdentifier</key><string>com.coreyhaines.sightline</string>
  <key>CFBundleName</key><string>Sightline</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Sightline listens while you read so the script can follow your voice.</string>
</dict>
</plist>
PLIST
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
echo "Built $app"
