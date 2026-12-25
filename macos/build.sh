#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="Auto Media Dashboard"
EXEC_NAME="AutoMediaDashboard"
VERSION="2.0.0"
ARCH="$(uname -m)"

BUILD_DIR="${SCRIPT_DIR}/build"
DIST_DIR="${SCRIPT_DIR}/dist"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
DMG_STAGING="${BUILD_DIR}/dmg-staging"
DMG_OUT="${DIST_DIR}/AutoMediaDashboard-${VERSION}-${ARCH}.dmg"
ICONSET_DIR="${BUILD_DIR}/AppIcon.iconset"

rm -rf "$BUILD_DIR" "$DIST_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$DIST_DIR" "$ICONSET_DIR"

echo "1/4 Preparing app icon..."
ICON_PNG="${BUILD_DIR}/icon_1024.png"
if [ -f "$SCRIPT_DIR/AppIcon.png" ]; then
  cp "$SCRIPT_DIR/AppIcon.png" "$ICON_PNG"
else
  swift "$SCRIPT_DIR/make_icon.swift" "$ICON_PNG"
fi

for sz in 16 32 128 256 512; do
  sips -z "$sz" "$sz" "$ICON_PNG" --out "${ICONSET_DIR}/icon_${sz}x${sz}.png" >/dev/null
  sz2=$((sz * 2))
  sips -z "$sz2" "$sz2" "$ICON_PNG" --out "${ICONSET_DIR}/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

echo "2/4 Compiling native Swift app (${ARCH})..."
swiftc -O \
  -target "${ARCH}-apple-macosx13.0" \
  -framework Cocoa \
  -framework WebKit \
  "$SCRIPT_DIR/main.swift" \
  -o "$APP_BUNDLE/Contents/MacOS/${EXEC_NAME}"

cp "$SCRIPT_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
chmod +x "$APP_BUNDLE/Contents/MacOS/${EXEC_NAME}"

echo "3/4 Ad-hoc signing app bundle..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --verbose "$APP_BUNDLE"

echo "4/4 Packaging DMG installer..."
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  "$DMG_OUT" >/dev/null

echo "DONE:"
ls -lh "$DMG_OUT"
