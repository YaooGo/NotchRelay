#!/usr/bin/env bash
# Builds and embeds macOS 27.3+ native ActivityKit + WidgetKit Dynamic Island support
# (NotchRelayIslandKit.framework + NotchRelayLiveExtension.appex) into an assembled NotchRelay.app.
#
# Gracefully no-ops on macOS 14-26 SDKs (such as GitHub Actions `macos-15` runners).
set -euo pipefail

APP_DIR="${1:-}"
BUILD_CONFIG="${2:-debug}" # debug | release
if [ -z "$APP_DIR" ] || [ ! -d "$APP_DIR" ]; then
  echo "Usage: $0 <path/to/NotchRelay.app> [debug|release]" >&2
  exit 1
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Locate a macOS 27.3+ SDK that ships macOS ActivityKit swiftinterface + Xcode swiftc.
SDK_PATH=""
SWIFTC_BIN=""

XCODE_SDK="/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX27.3.sdk"
XCODE_SWIFTC="/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"

if [ -f "$XCODE_SDK/System/Library/Frameworks/ActivityKit.framework/Versions/A/Modules/ActivityKit.swiftmodule/arm64e-apple-macos.swiftinterface" ] && [ -x "$XCODE_SWIFTC" ]; then
  SDK_PATH="$XCODE_SDK"
  SWIFTC_BIN="$XCODE_SWIFTC"
else
  ACTIVE_SDK="$(xcrun --show-sdk-path 2>/dev/null || true)"
  if [ -n "$ACTIVE_SDK" ] && [ -f "$ACTIVE_SDK/System/Library/Frameworks/ActivityKit.framework/Versions/A/Modules/ActivityKit.swiftmodule/arm64e-apple-macos.swiftinterface" ]; then
    SDK_PATH="$ACTIVE_SDK"
    SWIFTC_BIN="$(xcrun -f swiftc)"
  fi
fi

if [ "${NOTCHRELAY_COMPAT:-0}" = 1 ] || [ -z "$SDK_PATH" ] || [ -z "$SWIFTC_BIN" ]; then
  echo "==> Skipping native macOS 27.3 Dynamic Island extension (compatibility build)"
  if command -v codesign >/dev/null 2>&1; then
    SIGN_ID="${NOTCHRELAY_SIGN_IDENTITY:-}"
    if [ -z "$SIGN_ID" ]; then
      SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/NotchRelay Dev|Apple Development|Developer ID Application/{print $2; exit}')"
    fi
    if [ -n "$SIGN_ID" ]; then
      codesign --force --deep --sign "$SIGN_ID" "$APP_DIR" >/dev/null 2>&1 || true
    else
      codesign --force --deep --sign - -r='designated => identifier "io.github.yaoogo.NotchRelay"' "$APP_DIR" >/dev/null 2>&1 || true
    fi
  fi
  exit 0
fi

echo "==> Embedding native macOS 27.3 Dynamic Island (ActivityKit + WidgetKit)..."

HOST_PLIST="$APP_DIR/Contents/Info.plist"
SHORT_VERSION="$(plutil -extract CFBundleShortVersionString raw "$HOST_PLIST")"
BUILD_NUMBER="$(plutil -extract CFBundleVersion raw "$HOST_PLIST")"
OPT_FLAG="-Onone"
if [ "$BUILD_CONFIG" = "release" ]; then
  OPT_FLAG="-O"
fi

FW_DIR="$APP_DIR/Contents/Frameworks/NotchRelayIslandKit.framework"
APPEX_DIR="$APP_DIR/Contents/PlugIns/NotchRelayLiveExtension.appex"
LIVE_DIR="$ROOT_DIR/macos/LiveActivity"
APP_SRC_DIR="$ROOT_DIR/macos/Sources/NotchRelayApp"

rm -rf "$FW_DIR" "$APPEX_DIR"
mkdir -p "$FW_DIR/Versions/A/Modules" "$FW_DIR/Versions/A/Resources" "$APPEX_DIR/Contents/MacOS"

# 1. Shared ActivityAttributes framework
"$SWIFTC_BIN" \
  -target arm64-apple-macos27.3 \
  -sdk "$SDK_PATH" \
  "$OPT_FLAG" \
  -emit-library \
  -emit-module \
  -emit-module-path "$FW_DIR/Versions/A/Modules/NotchRelayIslandKit.swiftmodule" \
  -module-name NotchRelayIslandKit \
  -parse-as-library \
  -framework ActivityKit \
  -Xlinker -install_name -Xlinker @rpath/NotchRelayIslandKit.framework/Versions/A/NotchRelayIslandKit \
  "$LIVE_DIR/NotchRelayIslandKit/NotchRelayIslandAttributes.swift" \
  -o "$FW_DIR/Versions/A/NotchRelayIslandKit"

ln -s A "$FW_DIR/Versions/Current"
ln -s Versions/Current/NotchRelayIslandKit "$FW_DIR/NotchRelayIslandKit"
ln -s Versions/Current/Modules "$FW_DIR/Modules"
ln -s Versions/Current/Resources "$FW_DIR/Resources"

cat > "$FW_DIR/Versions/A/Resources/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>NotchRelayIslandKit</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.yaoogo.NotchRelay.IslandKit</string>
    <key>CFBundleName</key>
    <string>NotchRelayIslandKit</string>
    <key>CFBundlePackageType</key>
    <string>FMWK</string>
    <key>CFBundleShortVersionString</key>
    <string>${SHORT_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
</dict>
</plist>
PLIST

# 2. WidgetKit Live Activity extension (.appex) linked with _NSExtensionMain
"$SWIFTC_BIN" \
  -target arm64-apple-macos27.3 \
  -sdk "$SDK_PATH" \
  "$OPT_FLAG" \
  -application-extension \
  -parse-as-library \
  -I "$FW_DIR/Versions/A/Modules" \
  -F "$APP_DIR/Contents/Frameworks" \
  -framework NotchRelayIslandKit \
  -framework Foundation \
  -framework SwiftUI \
  -framework WidgetKit \
  -framework ActivityKit \
  -framework AppKit \
  -Xlinker -rpath -Xlinker @executable_path/../../../../Frameworks \
  -Xlinker -e -Xlinker _NSExtensionMain \
  "$LIVE_DIR/NotchRelayLiveExtension/NotchRelayLiveExtension.swift" \
  -o "$APPEX_DIR/Contents/MacOS/NotchRelayLiveExtension"

cat > "$APPEX_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>NotchRelay Dynamic Island</string>
    <key>CFBundleExecutable</key>
    <string>NotchRelayLiveExtension</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.yaoogo.NotchRelay.LiveExtension</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>NotchRelayLiveExtension</string>
    <key>CFBundlePackageType</key>
    <string>XPC!</string>
    <key>CFBundleShortVersionString</key>
    <string>${SHORT_VERSION}</string>
    <key>CFBundleSupportedPlatforms</key>
    <array>
        <string>MacOSX</string>
    </array>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>27.3</string>
    <key>NSSupportsLiveActivities</key>
    <true/>
    <key>NSExtension</key>
    <dict>
        <key>NSExtensionPointIdentifier</key>
        <string>com.apple.widgetkit-extension</string>
    </dict>
</dict>
</plist>
PLIST

# 3. Rebuild host NotchRelay executable linked against NotchRelayIslandKit + ActivityKit
"$SWIFTC_BIN" \
  -target arm64-apple-macos27.3 \
  -sdk "$SDK_PATH" \
  "$OPT_FLAG" \
  -parse-as-library \
  -D NOTCHRELAY_NATIVE_ISLAND \
  -I "$FW_DIR/Versions/A/Modules" \
  -F "$APP_DIR/Contents/Frameworks" \
  -framework NotchRelayIslandKit \
  -framework ActivityKit \
  -framework SwiftUI \
  -framework AppKit \
  -framework Carbon \
  -framework Combine \
  -framework Foundation \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  "$APP_SRC_DIR"/*.swift \
  -o "$APP_DIR/Contents/MacOS/NotchRelay"

chmod +x "$APP_DIR/Contents/MacOS/NotchRelay" "$APPEX_DIR/Contents/MacOS/NotchRelayLiveExtension"

# 4. Ensure host Info.plist declares Live Activities, + notchrelay:// URL scheme.
# Remove LSUIElement from Info.plist when embedding Live Activities so macOS `chronod` caches
# the WidgetKit extension cleanly (NotchRelayApp still runs as `.accessory` in code with no Dock icon).
/usr/libexec/PlistBuddy -c "Set :LSMinimumSystemVersion 27.3" "$HOST_PLIST"
/usr/libexec/PlistBuddy -c "Delete :LSUIElement" "$HOST_PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Delete :NSSupportsLiveActivities" "$HOST_PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :NSSupportsLiveActivities bool true" "$HOST_PLIST"
/usr/libexec/PlistBuddy -c "Delete :NSSupportsLiveActivitiesFrequentUpdates" "$HOST_PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :NSSupportsLiveActivitiesFrequentUpdates bool true" "$HOST_PLIST"
/usr/libexec/PlistBuddy -c "Delete :CFBundleURLTypes" "$HOST_PLIST" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes array" "$HOST_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:0 dict" "$HOST_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:0:CFBundleURLName string io.github.yaoogo.NotchRelay" "$HOST_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes array" "$HOST_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string notchrelay" "$HOST_PLIST"

# 5. Sign inside-out (framework -> sandboxed appex -> host app) and register extension
if command -v codesign >/dev/null 2>&1; then
  SIGN_ID="${NOTCHRELAY_SIGN_IDENTITY:-}"
  if [ -z "$SIGN_ID" ]; then
    SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/NotchRelay Dev|Apple Development|Developer ID Application/{print $2; exit}')"
  fi
  if [ -n "$SIGN_ID" ]; then
    codesign --force --sign "$SIGN_ID" "$FW_DIR" >/dev/null
    codesign --force --sign "$SIGN_ID" --entitlements "$LIVE_DIR/NotchRelayLiveExtension/entitlements.plist" "$APPEX_DIR" >/dev/null
    codesign --force --sign "$SIGN_ID" "$APP_DIR" >/dev/null
  else
    codesign --force --sign - "$FW_DIR" >/dev/null
    codesign --force --sign - --entitlements "$LIVE_DIR/NotchRelayLiveExtension/entitlements.plist" "$APPEX_DIR" >/dev/null
    codesign --force --sign - -r='designated => identifier "io.github.yaoogo.NotchRelay"' "$APP_DIR" >/dev/null
  fi
fi

/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f -R "$APP_DIR" >/dev/null 2>&1 || true
if command -v pluginkit >/dev/null 2>&1; then
  pluginkit -a "$APPEX_DIR" >/dev/null 2>&1 || true
fi

echo "==> Embedded native macOS 27.3 Dynamic Island extension cleanly"
