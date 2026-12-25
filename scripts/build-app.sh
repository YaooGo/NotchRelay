#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/NotchRelay.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

RAW_VERSION="$(cat "$ROOT_DIR/core/cmd/notchrelay/VERSION")"
if [[ -n "${VERSION:-}" && "${VERSION#v}" != "$RAW_VERSION" ]]; then
  echo "Expected v$RAW_VERSION, got $VERSION" >&2
  exit 1
fi
BUNDLE_VERSION="${RAW_VERSION#v}"

TARGET_ARCH="${NOTCHRELAY_ARCH:-arm64}"
if [[ "$TARGET_ARCH" != "arm64" ]]; then
  echo "Unsupported NOTCHRELAY_ARCH: $TARGET_ARCH (only Apple Silicon arm64 is supported)" >&2
  exit 1
fi

echo "==> Building Go core CLI (notchrelay ${BUNDLE_VERSION}, arch=${TARGET_ARCH})..."
mkdir -p "$DIST_DIR"
(cd "$ROOT_DIR/core" && CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 go build -o "$DIST_DIR/notchrelay" ./cmd/notchrelay)

MIN_MACOS="12.0"

echo "==> Building macOS SwiftUI app (NotchRelayApp, arch=${TARGET_ARCH}, macOS ${MIN_MACOS}+)..."
(cd "$ROOT_DIR/macos" && swift build -c release --arch arm64)
SWIFT_BIN="$(cd "$ROOT_DIR/macos" && swift build -c release --arch arm64 --show-bin-path)/NotchRelayApp"

echo "==> Assembling $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$SWIFT_BIN" "$MACOS_DIR/NotchRelay"
cp "$DIST_DIR/notchrelay" "$RESOURCES_DIR/notchrelay"
chmod +x "$MACOS_DIR/NotchRelay" "$RESOURCES_DIR/notchrelay"

# Generate native macOS AppIcon.icns
ICON_TMP="$(mktemp -d)"
trap 'rm -rf "$ICON_TMP"' EXIT
ICON_PNG="$ICON_TMP/icon_1024.png"
ICONSET_DIR="$ICON_TMP/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

if swift "$ROOT_DIR/scripts/make-icon.swift" "$ICON_PNG" >/dev/null 2>&1; then
  for sz in 16 32 128 256 512; do
    sips -z "$sz" "$sz" "$ICON_PNG" --out "$ICONSET_DIR/icon_${sz}x${sz}.png" >/dev/null
    sz2=$((sz * 2))
    sips -z "$sz2" "$sz2" "$ICON_PNG" --out "$ICONSET_DIR/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
  echo "==> Generated AppIcon.icns"
fi

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>NotchRelay</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.yaoogo.NotchRelay</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>NotchRelay</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${BUNDLE_VERSION}</string>
    <key>CFBundleSupportedPlatforms</key>
    <array>
        <string>MacOSX</string>
    </array>
    <key>CFBundleVersion</key>
    <string>1001</string>
    <key>LSMinimumSystemVersion</key>
    <string>12.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

LIVE_COMPAT="${NOTCHRELAY_COMPAT:-0}"

if [ -x "$ROOT_DIR/scripts/build-live-activity.sh" ]; then
  NOTCHRELAY_COMPAT="$LIVE_COMPAT" "$ROOT_DIR/scripts/build-live-activity.sh" "$APP_DIR" release
elif command -v codesign >/dev/null 2>&1; then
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

echo "==> Built successfully: $APP_DIR"
