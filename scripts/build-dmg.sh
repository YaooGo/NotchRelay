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
ARCH="${NOTCHRELAY_ARCH:-$(uname -m)}"
if [[ "$ARCH" == "amd64" ]]; then
  ARCH="x86_64"
fi

VERSION="${RAW_VERSION}" NOTCHRELAY_ARCH="${ARCH}" "$ROOT_DIR/scripts/build-app.sh"

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

cp -R "$DIST_DIR/NotchRelay.app" "$STAGE_DIR/NotchRelay.app"
ln -s /Applications "$STAGE_DIR/Applications"

suffix=""
if [ -d "$STAGE_DIR/NotchRelay.app/Contents/PlugIns/NotchRelayLiveExtension.appex" ]; then
  suffix="-island"
fi
DMG_NAME="NotchRelay-${TAG_VERSION}-macos-${ARCH}${suffix}.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
rm -f "$DMG_PATH"

echo "==> Packaging macOS installer DMG: $DMG_PATH"
hdiutil create \
  -volname "NotchRelay ${TAG_VERSION}" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

echo "==> Created installer: $DMG_PATH"
