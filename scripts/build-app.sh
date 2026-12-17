#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/NotchRelay.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "==> Building Go core CLI (notchrelay)..."
mkdir -p "$DIST_DIR"
(cd "$ROOT_DIR/core" && go build -o "$DIST_DIR/notchrelay" ./cmd/notchrelay)

echo "==> Building macOS SwiftUI app (NotchRelayApp)..."
(cd "$ROOT_DIR/macos" && swift build -c release)
SWIFT_BIN="$(cd "$ROOT_DIR/macos" && swift build -c release --show-bin-path)/NotchRelayApp"

echo "==> Assembling $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$SWIFT_BIN" "$MACOS_DIR/NotchRelay"
cp "$DIST_DIR/notchrelay" "$RESOURCES_DIR/notchrelay"
chmod +x "$MACOS_DIR/NotchRelay" "$RESOURCES_DIR/notchrelay"

cat > "$CONTENTS_DIR/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>NotchRelay</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.yaoogo.NotchRelay</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>NotchRelay</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "==> Built successfully: $APP_DIR"
echo "    Launch with: open \"$APP_DIR\""
