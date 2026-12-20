#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="家庭影院"
EXEC_NAME="FamilyCinema"
BUNDLE_ID="com.ivmym.family-cinema"
VERSION="2.0.0"
MIN_IOS="16.0"
SDK_NAME="${IOS_SDK:-iphonesimulator}"

BUILD_DIR="${SCRIPT_DIR}/build/${SDK_NAME}"
DIST_DIR="${SCRIPT_DIR}/dist"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"

if [ "$SDK_NAME" = "iphoneos" ]; then
  TARGET="arm64-apple-ios${MIN_IOS}"
  PLATFORM="iphoneos"
else
  TARGET="arm64-apple-ios${MIN_IOS}-simulator"
  PLATFORM="iphonesimulator"
  SDK_NAME="iphonesimulator"
fi

SDK_PATH="$(xcrun --sdk "$SDK_NAME" --show-sdk-path)"

rm -rf "$BUILD_DIR"
mkdir -p "$APP_BUNDLE" "$DIST_DIR"

echo "1/5 Preparing opaque 1024 app icon..."
ICON_SRC="${SCRIPT_DIR}/AppIcon.png"
if [ ! -f "$ICON_SRC" ]; then
  ICON_SRC="${SCRIPT_DIR}/../macos/AppIcon.png"
fi
ICON_OPAQUE="${BUILD_DIR}/AppIcon-1024.png"
swift "$SCRIPT_DIR/flatten_icon.swift" "$ICON_SRC" "$ICON_OPAQUE"
mkdir -p "${SCRIPT_DIR}/Assets.xcassets/AppIcon.appiconset"
cp "$ICON_OPAQUE" "${SCRIPT_DIR}/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
sips -z 1024 1024 "${SCRIPT_DIR}/Assets.xcassets/AppIcon.appiconset/AppIcon.png" >/dev/null

echo "2/5 Compiling asset catalog (${PLATFORM})..."
PARTIAL_PLIST="${BUILD_DIR}/assetcatalog_generated_info.plist"
xcrun actool \
  "${SCRIPT_DIR}/Assets.xcassets" \
  --compile "$APP_BUNDLE" \
  --platform "$PLATFORM" \
  --minimum-deployment-target "$MIN_IOS" \
  --app-icon AppIcon \
  --output-partial-info-plist "$PARTIAL_PLIST" \
  --output-format human-readable-text >/dev/null

echo "3/5 Compiling native Swift iOS app (${TARGET})..."
SDKROOT="$SDK_PATH" xcrun --sdk "$SDK_NAME" swiftc -O \
  -parse-as-library \
  -module-name "$EXEC_NAME" \
  -target "$TARGET" \
  -sdk "$SDK_PATH" \
  -framework UIKit \
  -framework WebKit \
  "$SCRIPT_DIR/AppDelegate.swift" \
  -o "$APP_BUNDLE/${EXEC_NAME}"

cp "$SCRIPT_DIR/Info.plist" "$APP_BUNDLE/Info.plist"
if [ -f "$PARTIAL_PLIST" ]; then
  /usr/libexec/PlistBuddy -c "Merge ${PARTIAL_PLIST}" "$APP_BUNDLE/Info.plist" >/dev/null || true
fi
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${BUNDLE_ID}" "$APP_BUNDLE/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "$APP_BUNDLE/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${VERSION}" "$APP_BUNDLE/Info.plist"
chmod +x "$APP_BUNDLE/${EXEC_NAME}"

echo "4/5 Ad-hoc signing app bundle..."
codesign --force --sign - --timestamp=none "$APP_BUNDLE"
codesign --verify --verbose "$APP_BUNDLE"

echo "5/5 Packaging artifacts..."
ZIP_OUT="${DIST_DIR}/FamilyCinema-${VERSION}-${PLATFORM}.zip"
(
  cd "$BUILD_DIR"
  ditto -c -k --keepParent "${APP_NAME}.app" "$ZIP_OUT"
)

if [ "$SDK_NAME" = "iphonesimulator" ] && [ "${INSTALL_SIMULATOR:-0}" = "1" ]; then
  DEVICE_ID="${SIMULATOR_UDID:-}"
  if [ -z "$DEVICE_ID" ]; then
    DEVICE_ID="$(xcrun simctl list devices available | awk -F '[()]' '/iPhone/{print $2; exit}')"
  fi
  echo "Installing onto simulator ${DEVICE_ID}..."
  xcrun simctl boot "$DEVICE_ID" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$DEVICE_ID" -b
  xcrun simctl install "$DEVICE_ID" "$APP_BUNDLE"
  if [ -n "${FAMILY_CINEMA_SERVER_URL:-}" ]; then
    SIMCTL_CHILD_FAMILY_CINEMA_SERVER_URL="$FAMILY_CINEMA_SERVER_URL" \
      xcrun simctl launch "$DEVICE_ID" "$BUNDLE_ID" -serverURL "$FAMILY_CINEMA_SERVER_URL" || true
  else
    xcrun simctl launch "$DEVICE_ID" "$BUNDLE_ID" || true
  fi
fi

echo "DONE:"
ls -lh "$APP_BUNDLE/${EXEC_NAME}" "$ZIP_OUT"
echo "App bundle: $APP_BUNDLE"
