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

TARGET_ARCH="${NOTCHRELAY_ARCH:-$(uname -m)}"
if [[ "$TARGET_ARCH" == "amd64" ]]; then
  TARGET_ARCH="x86_64"
fi

case "$TARGET_ARCH" in
  arm64|x86_64|universal) ;;
  *)
    echo "Unsupported NOTCHRELAY_ARCH: $TARGET_ARCH (expected arm64, x86_64, or universal)" >&2
    exit 1
    ;;
esac

echo "==> Building Go core CLI (notchrelay ${BUNDLE_VERSION}, arch=${TARGET_ARCH})..."
mkdir -p "$DIST_DIR"
case "$TARGET_ARCH" in
  arm64)
    (cd "$ROOT_DIR/core" && CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 go build -o "$DIST_DIR/notchrelay" ./cmd/notchrelay)
    ;;
  x86_64)
    (cd "$ROOT_DIR/core" && CGO_ENABLED=0 GOOS=darwin GOARCH=amd64 go build -o "$DIST_DIR/notchrelay" ./cmd/notchrelay)
    ;;
  universal)
    (cd "$ROOT_DIR/core" && CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 go build -o "$DIST_DIR/notchrelay.arm64" ./cmd/notchrelay)
    (cd "$ROOT_DIR/core" && CGO_ENABLED=0 GOOS=darwin GOARCH=amd64 go build -o "$DIST_DIR/notchrelay.x86_64" ./cmd/notchrelay)
    lipo -create "$DIST_DIR/notchrelay.arm64" "$DIST_DIR/notchrelay.x86_64" -output "$DIST_DIR/notchrelay"
    rm -f "$DIST_DIR/notchrelay.arm64" "$DIST_DIR/notchrelay.x86_64"
    ;;
esac

MIN_MACOS="12.0"

find_x86_64_sdk() {
  for candidate in \
    "/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk" \
    "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" \
    "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk" \
    "$(xcrun --show-sdk-path 2>/dev/null || true)"; do
    if [[ -n "$candidate" && -d "$candidate" ]]; then
      echo "$candidate"
      return 0
    fi
  done
  return 1
}

active_swift_supports_arch() {
  local arch="$1"
  local swiftc_bin
  swiftc_bin="$(xcrun -f swiftc 2>/dev/null || command -v swiftc || true)"
  [[ -n "$swiftc_bin" ]] || return 1
  local compat_lib
  compat_lib="$(cd "$(dirname "$swiftc_bin")/.." && pwd)/lib/swift/macosx/libswiftCompatibility56.a"
  [[ -f "$compat_lib" ]] || return 0
  lipo -archs "$compat_lib" 2>/dev/null | tr ' ' '\n' | grep -qx "$arch"
}

build_swift_slice() {
  local arch="$1"
  local out_bin="$2"

  if active_swift_supports_arch "$arch"; then
    (cd "$ROOT_DIR/macos" && swift build -c release --arch "$arch")
    local built_bin
    built_bin="$(cd "$ROOT_DIR/macos" && swift build -c release --arch "$arch" --show-bin-path)/NotchRelayApp"
    cp "$built_bin" "$out_bin"
    return 0
  fi

  local xcode_swiftc="/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"
  local xcode_compat="/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/macosx/libswiftCompatibility56.a"
  if [[ ! -x "$xcode_swiftc" ]] || ! lipo -archs "$xcode_compat" 2>/dev/null | tr ' ' '\n' | grep -qx "$arch"; then
    echo "Active Swift toolchain lacks ${arch} compatibility libraries and Xcode toolchain is unavailable." >&2
    exit 1
  fi

  local sdk_path
  sdk_path="$(find_x86_64_sdk)"
  echo "==> Active CommandLineTools lacks ${arch} Swift compat libs; compiling ${arch} slice with Xcode swiftc (SDK: $(basename "$sdk_path"))..."
  "$xcode_swiftc" \
    -target "${arch}-apple-macos${MIN_MACOS}" \
    -sdk "$sdk_path" \
    -O \
    -parse-as-library \
    -framework SwiftUI \
    -framework AppKit \
    -framework Carbon \
    -framework Combine \
    -framework Foundation \
    -framework UniformTypeIdentifiers \
    "$ROOT_DIR/macos/Sources/NotchRelayApp"/*.swift \
    -o "$out_bin"
}

echo "==> Building macOS SwiftUI app (NotchRelayApp, arch=${TARGET_ARCH}, macOS ${MIN_MACOS}+)..."
SWIFT_BIN="$DIST_DIR/NotchRelayApp.${TARGET_ARCH}"
rm -f "$SWIFT_BIN" "$DIST_DIR/NotchRelayApp.arm64" "$DIST_DIR/NotchRelayApp.x86_64"
case "$TARGET_ARCH" in
  arm64|x86_64)
    build_swift_slice "$TARGET_ARCH" "$SWIFT_BIN"
    ;;
  universal)
    build_swift_slice arm64 "$DIST_DIR/NotchRelayApp.arm64"
    build_swift_slice x86_64 "$DIST_DIR/NotchRelayApp.x86_64"
    lipo -create "$DIST_DIR/NotchRelayApp.arm64" "$DIST_DIR/NotchRelayApp.x86_64" -output "$SWIFT_BIN"
    rm -f "$DIST_DIR/NotchRelayApp.arm64" "$DIST_DIR/NotchRelayApp.x86_64"
    ;;
esac

echo "==> Assembling $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$SWIFT_BIN" "$MACOS_DIR/NotchRelay"
rm -f "$SWIFT_BIN"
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
if [[ "$TARGET_ARCH" != "arm64" ]]; then
  LIVE_COMPAT=1
fi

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
