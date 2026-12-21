#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
version="$(cat "$ROOT_DIR/core/cmd/notchrelay/VERSION")"
dmg="${1:?Specify the installer path}"
hdiutil verify "$dmg"
mount_dir="$(mktemp -d)"
trap 'hdiutil detach "$mount_dir" >/dev/null || true; rmdir "$mount_dir"' EXIT
hdiutil attach -readonly -nobrowse -mountpoint "$mount_dir" "$dmg"
app="$mount_dir/NotchRelay.app"
codesign --verify --deep --strict --verbose "$app"
plist="$app/Contents/Info.plist"
test "$(plutil -extract CFBundleShortVersionString raw "$plist")" = "$version"
expected_minos="$(plutil -extract LSMinimumSystemVersion raw "$plist")"
actual_minos="$(xcrun vtool -show-build "$app/Contents/MacOS/NotchRelay" | awk '/minos/{print $2}' | sort -u)"
test "$actual_minos" = "$expected_minos"
case "$dmg" in
  *-macos-universal.dmg)
    lipo "$app/Contents/MacOS/NotchRelay" -verify_arch arm64
    lipo "$app/Contents/MacOS/NotchRelay" -verify_arch x86_64
    lipo "$app/Contents/Resources/notchrelay" -verify_arch arm64
    lipo "$app/Contents/Resources/notchrelay" -verify_arch x86_64
    ;;
  *-macos-x86_64.dmg)
    lipo "$app/Contents/MacOS/NotchRelay" -verify_arch x86_64
    lipo "$app/Contents/Resources/notchrelay" -verify_arch x86_64
    ;;
  *)
    lipo "$app/Contents/MacOS/NotchRelay" -verify_arch arm64
    lipo "$app/Contents/Resources/notchrelay" -verify_arch arm64
    ;;
esac
extension="$app/Contents/PlugIns/NotchRelayLiveExtension.appex"
if [[ "$dmg" != *-island.dmg ]]; then
  test ! -d "$extension"
  test "$expected_minos" = 12.0
  echo "Verified standard NotchRelay $version ($dmg)"
  exit 0
fi
test "$(plutil -extract LSMinimumSystemVersion raw "$plist")" = 27.3
framework="$app/Contents/Frameworks/NotchRelayIslandKit.framework"
for binary in "$extension/Contents/MacOS/NotchRelayLiveExtension" "$framework/NotchRelayIslandKit"; do
  test -x "$binary"
  lipo "$binary" -verify_arch arm64
done
for plist in "$extension/Contents/Info.plist" "$framework/Resources/Info.plist"; do
  test "$(plutil -extract CFBundleShortVersionString raw "$plist")" = "$version"
done
echo "Verified NotchRelay $version with native Live Activity support"
