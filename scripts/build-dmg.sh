#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
RAW_VERSION="${VERSION:-0.1.0}"
TAG_VERSION="v${RAW_VERSION#v}"
ARCH="$(uname -m)"

VERSION="${RAW_VERSION}" "$ROOT_DIR/scripts/build-app.sh"

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

cp -R "$DIST_DIR/NotchRelay.app" "$STAGE_DIR/NotchRelay.app"
ln -s /Applications "$STAGE_DIR/Applications"

DMG_NAME="NotchRelay-${TAG_VERSION}-macos-${ARCH}.dmg"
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
