#!/bin/bash
# Build the designed StayAwake DMG (Midnight Teal Classic) from an
# already-built StayAwake.app + "StayAwake Uninstaller.app" in the repo
# root. macOS only (hdiutil + Finder layout). Same proven pattern as the
# other StarterDev Mac apps.
# Usage: bash packaging/make-dmg.sh [version]   e.g. bash packaging/make-dmg.sh 2.8.0
# Produces: StayAwake.dmg  (the zip asset for the in-app updater is separate)
set -euo pipefail
# Surface the failing line as a CI annotation (job logs need admin rights).
trap 'echo "::error::make-dmg.sh failed at line $LINENO: $BASH_COMMAND"' ERR
cd "$(dirname "$0")/.."

VERSION="${1:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' StayAwake.app/Contents/Info.plist)}"
DMG="StayAwake.dmg"
VOLNAME="StayAwake ${VERSION}"
STAGE="$(mktemp -d)/dmg-stage"
RW_DMG="$(mktemp -d)/rw.dmg"
mkdir -p "$STAGE/.background"

echo "Packaging $DMG (volume: $VOLNAME)"
cp -R StayAwake.app "$STAGE/StayAwake.app"
cp -R "StayAwake Uninstaller.app" "$STAGE/StayAwake Uninstaller.app"
ln -s /Applications "$STAGE/Applications"
swift packaging/make-background.swift "$STAGE/.background/background.png" "v${VERSION}"
if [ -f AppIcon.icns ]; then
  cp AppIcon.icns "$STAGE/.VolumeIcon.icns"
fi

# Read-write image first so Finder layout can be written into it.
# NOTE: hdiutil create -srcfolder can drop dotfiles (.background/,
# .VolumeIcon.icns), which failed CI's Verify DMG contents step — so copy
# them into the mounted RW image explicitly after attach. (Creating an
# empty sized image instead failed on the CI runner, line-annotated.)
hdiutil create -volname "$VOLNAME" -srcfolder "$STAGE" -ov -format UDRW -fs HFS+ "$RW_DMG" >/dev/null
MOUNT_DIR="$(hdiutil attach "$RW_DMG" -nobrowse | awk -F'\t' '/\/Volumes\// {print $NF}' | tail -1)"
echo "Mounted at $MOUNT_DIR"
mkdir -p "$MOUNT_DIR/.background"
cp "$STAGE/.background/background.png" "$MOUNT_DIR/.background/background.png"
ls -la "$MOUNT_DIR"

# Finder window: 660x600, Midnight Teal background, drag layout.
osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$VOLNAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 720}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 96
    set background picture of viewOptions to file ".background:background.png"
    set position of item "StayAwake.app" of container window to {165, 300}
    set position of item "Applications" of container window to {495, 300}
    set position of item "StayAwake Uninstaller.app" of container window to {330, 500}
    update without registering applications
    delay 2
    close
  end tell
end tell
APPLESCRIPT

# Volume icon last: Finder layout above can strip .VolumeIcon.icns from
# the mounted image (CI-verified: present after copy, missing in final).
if [ -f "$STAGE/.VolumeIcon.icns" ]; then
  cp "$STAGE/.VolumeIcon.icns" "$MOUNT_DIR/.VolumeIcon.icns"
fi
# Volume icon flag (best effort; needs Xcode tools for SetFile).
SetFile -a C "$MOUNT_DIR" 2>/dev/null || true
ls -la "$MOUNT_DIR"
[ -f "$MOUNT_DIR/.VolumeIcon.icns" ] || echo "::error::.VolumeIcon.icns missing before detach"
[ -f "$MOUNT_DIR/.background/background.png" ] || echo "::error::background.png missing before detach"
sync
hdiutil detach "$MOUNT_DIR" >/dev/null
rm -f "$DMG"
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null
rm -rf "$(dirname "$STAGE")" "$(dirname "$RW_DMG")"
echo "Built $DMG"
shasum -a 256 "$DMG"

# Self-verify the final image so a contents problem fails here with a
# visible diagnostic instead of only in CI's verify step.
VERIFY_DIR="$(hdiutil attach "$DMG" -nobrowse -readonly | awk -F'\t' '/\/Volumes\// {print $NF}' | tail -1)"
echo "Verifying contents at $VERIFY_DIR"
ls -la "$VERIFY_DIR"
FAIL=0
for item in "StayAwake.app" "StayAwake Uninstaller.app"; do
  [ -d "$VERIFY_DIR/$item" ] || { echo "::error::DMG missing $item"; FAIL=1; }
done
[ -L "$VERIFY_DIR/Applications" ] || { echo "::error::DMG missing Applications symlink"; FAIL=1; }
[ -f "$VERIFY_DIR/.background/background.png" ] || { echo "::error::DMG missing .background/background.png"; FAIL=1; }
[ -f "$VERIFY_DIR/.VolumeIcon.icns" ] || { echo "::error::DMG missing .VolumeIcon.icns"; FAIL=1; }
hdiutil detach "$VERIFY_DIR" >/dev/null
[ "$FAIL" -eq 0 ] || exit 1
echo "DMG contents verified"
