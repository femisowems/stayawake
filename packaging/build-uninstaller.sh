#!/bin/bash
# Build "StayAwake Uninstaller.app" from packaging/Uninstaller.swift.
# macOS only (swiftc + iconutil). Ad-hoc signed, not notarized.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="StayAwake Uninstaller.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' StayAwake.app/Contents/Info.plist 2>/dev/null || echo 2.8.0)"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -framework Cocoa \
  -o "$APP/Contents/MacOS/StayAwakeUninstaller" packaging/Uninstaller.swift

# Midnight Teal uninstaller icon, generated from source each build.
ICONSET="$(mktemp -d)/UninstallerIcon.iconset"
swift packaging/make-uninstaller-icon.swift "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/UninstallerIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>StayAwake Uninstaller</string>
  <key>CFBundleDisplayName</key><string>StayAwake Uninstaller</string>
  <key>CFBundleIdentifier</key><string>io.starterdev.stayawake.uninstaller</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>StayAwakeUninstaller</string>
  <key>CFBundleIconFile</key><string>UninstallerIcon</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>The uninstaller removes StayAwake's login item, if one was set.</string>
  <key>NSHumanReadableCopyright</key><string>Developed by StarterDev. No data collected.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP (v$VERSION)"
