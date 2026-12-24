#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
RAW_VERSION="$(cat "$ROOT_DIR/core/cmd/notchrelay/VERSION")"
if [[ -n "${VERSION:-}" && "${VERSION#v}" != "$RAW_VERSION" ]]; then
  echo "Expected v$RAW_VERSION, got $VERSION" >&2
  exit 1
fi
TAG_VERSION="v${RAW_VERSION#v}"
ARCH="${NOTCHRELAY_ARCH:-arm64}"
if [[ "$ARCH" != "arm64" ]]; then
  echo "Unsupported NOTCHRELAY_ARCH: $ARCH (only Apple Silicon arm64 is supported)" >&2
  exit 1
fi

if [[ "${NOTCHRELAY_SKIP_APP_BUILD:-0}" != "1" ]]; then
  VERSION="${RAW_VERSION}" NOTCHRELAY_ARCH="${ARCH}" "$ROOT_DIR/scripts/build-app.sh"
elif [[ ! -d "$DIST_DIR/NotchRelay.app" ]]; then
  echo "NOTCHRELAY_SKIP_APP_BUILD=1 set, but $DIST_DIR/NotchRelay.app does not exist." >&2
  exit 1
fi

WORK_DIR="$(mktemp -d)"
STAGE_DIR="$WORK_DIR/stage"
RW_DMG="$WORK_DIR/NotchRelay-rw.dmg"
MOUNT_DIR=""
mkdir -p "$STAGE_DIR"

cleanup() {
  if [[ -n "$MOUNT_DIR" && -d "$MOUNT_DIR" ]]; then
    hdiutil detach "$MOUNT_DIR" -quiet 2>/dev/null || hdiutil detach -force "$MOUNT_DIR" -quiet 2>/dev/null || true
  fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

cp -R "$DIST_DIR/NotchRelay.app" "$STAGE_DIR/NotchRelay.app"
ln -s /Applications "$STAGE_DIR/Applications"

suffix=""
if [ -d "$STAGE_DIR/NotchRelay.app/Contents/PlugIns/NotchRelayLiveExtension.appex" ]; then
  suffix="-island"
fi
DMG_NAME="NotchRelay-${TAG_VERSION}-macos-${ARCH}${suffix}.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
rm -f "$DMG_PATH"

VOL_NAME="NotchRelay Installer"
BG_FILENAME="background.tiff"
BG_DIR="$STAGE_DIR/.background"
mkdir -p "$BG_DIR"

echo "==> Generating Retina DMG installer background..."
BG_1X="$WORK_DIR/bg@1x.png"
BG_2X="$WORK_DIR/bg@2x.png"
swift "$ROOT_DIR/scripts/make-dmg-bg.swift" "$BG_1X" --scale 1
swift "$ROOT_DIR/scripts/make-dmg-bg.swift" "$BG_2X" --scale 2
if command -v tiffutil >/dev/null 2>&1; then
  tiffutil -cathidpicheck "$BG_1X" "$BG_2X" -out "$BG_DIR/$BG_FILENAME"
else
  BG_FILENAME="background.png"
  cp "$BG_2X" "$BG_DIR/$BG_FILENAME"
fi

APP_ICON_ICNS="$STAGE_DIR/NotchRelay.app/Contents/Resources/AppIcon.icns"

# Estimate stage size with comfortable headroom for HFS+ metadata and .DS_Store
STAGE_KB="$(du -sk "$STAGE_DIR" | awk '{print $1}')"
DMG_SIZE_MB="$(( (STAGE_KB / 1024) + 32 ))"

echo "==> Creating temporary read-write DMG (${DMG_SIZE_MB}m)..."
hdiutil create \
  -volname "$VOL_NAME" \
  -srcfolder "$STAGE_DIR" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -size "${DMG_SIZE_MB}m" \
  -format UDRW \
  -ov \
  "$RW_DMG" >/dev/null

# Attach RW DMG so we can stamp custom volume icon and Finder .DS_Store layout
ATTACH_PLIST="$WORK_DIR/attach.plist"
hdiutil attach -readwrite -noverify -noautoopen -plist "$RW_DMG" > "$ATTACH_PLIST"
MOUNT_DIR="$(/usr/bin/python3 -c '
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    data = plistlib.load(f)
for ent in data.get("system-entities", []):
    mp = ent.get("mount-point")
    if mp:
        print(mp)
        break
' "$ATTACH_PLIST")"

if [[ -z "$MOUNT_DIR" || ! -d "$MOUNT_DIR" ]]; then
  echo "Failed to mount temporary DMG for styling." >&2
  exit 1
fi
MOUNT_VOL_NAME="$(basename "$MOUNT_DIR")"

# Configure Finder window appearance (.DS_Store) unless headless/plain mode is requested
if [[ "${NOTCHRELAY_DMG_PLAIN:-0}" != "1" ]] && pgrep -qx Finder 2>/dev/null; then
  echo "==> Configuring Finder installer window layout..."
  # Window content area: 660 x 420 pt (+28 pt macOS title bar = 448 pt total height)
  if osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$MOUNT_VOL_NAME"
    open
    set theWindow to container window
    set current view of theWindow to icon view
    set toolbar visible of theWindow to false
    set statusbar visible of theWindow to false
    set the bounds of theWindow to {160, 120, 820, 568}
    set viewOptions to the icon view options of theWindow
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 128
    set text size of viewOptions to 13
    set bgFile to (POSIX file "$MOUNT_DIR/.background/$BG_FILENAME" as alias)
    set background picture of viewOptions to bgFile
    set position of item "NotchRelay.app" of theWindow to {170, 200}
    set position of item "Applications" of theWindow to {446, 200}
    try
      set extension hidden of item "NotchRelay.app" to true
    end try
    update without registering applications
    delay 1
    close
    open
    delay 1
    close
  end tell
end tell
APPLESCRIPT
  then
    # Wait briefly for Finder to flush .DS_Store to the volume
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      if [[ -s "$MOUNT_DIR/.DS_Store" ]]; then
        break
      fi
      sleep 0.3
    done
    if [[ -f "$MOUNT_DIR/.DS_Store" ]]; then
      chmod 644 "$MOUNT_DIR/.DS_Store" || true
    fi
  else
    echo "Warning: Finder layout scripting failed; continuing with unstyled DMG layout." >&2
  fi
else
  echo "==> Skipping Finder layout scripting (headless or NOTCHRELAY_DMG_PLAIN=1)."
fi

# Install compact Retina custom volume icon & hide internal installer assets
# AFTER Finder closes so Finder's volume update does not clear the HFS+ custom-icon flag.
if [[ -f "$APP_ICON_ICNS" ]]; then
  VOL_ICON_OUT="$MOUNT_DIR/.VolumeIcon.icns"
  VOL_ICON_PNG="$WORK_DIR/vol_icon_256.png"
  VOL_ICONSET="$WORK_DIR/VolIcon.iconset"
  if command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1 \
    && sips -s format png -z 256 256 "$APP_ICON_ICNS" --out "$VOL_ICON_PNG" >/dev/null 2>&1; then
    mkdir -p "$VOL_ICONSET"
    for sz in 16 32 128; do
      sips -z "$sz" "$sz" "$VOL_ICON_PNG" --out "$VOL_ICONSET/icon_${sz}x${sz}.png" >/dev/null
      sz2=$((sz * 2))
      sips -z "$sz2" "$sz2" "$VOL_ICON_PNG" --out "$VOL_ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
    done
    iconutil -c icns "$VOL_ICONSET" -o "$VOL_ICON_OUT"
  else
    cp "$APP_ICON_ICNS" "$VOL_ICON_OUT"
  fi
fi
if command -v SetFile >/dev/null 2>&1; then
  [[ -d "$MOUNT_DIR/.background" ]] && SetFile -a V "$MOUNT_DIR/.background" || true
  if [[ -f "$MOUNT_DIR/.VolumeIcon.icns" ]]; then
    SetFile -a V "$MOUNT_DIR/.VolumeIcon.icns" || true
    SetFile -a C "$MOUNT_DIR" || true
  fi
fi

# Clean up macOS indexing artifacts inside the image and flush writes
rm -rf "$MOUNT_DIR/.fseventsd" "$MOUNT_DIR/.Trashes" 2>/dev/null || true
sync
sleep 1

hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach -force "$MOUNT_DIR" -quiet
MOUNT_DIR=""

echo "==> Compressing final macOS installer DMG: $DMG_PATH"
hdiutil convert \
  "$RW_DMG" \
  -format UDZO \
  -imagekey zlib-level=9 \
  -ov \
  -o "$DMG_PATH" >/dev/null

echo "==> Created installer: $DMG_PATH"
